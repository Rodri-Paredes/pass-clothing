-- CRM: filtros y orden para trabajar clientes desde el ERP.
-- Es una función nueva para no alterar la RPC usada por versiones anteriores.

CREATE OR REPLACE FUNCTION public.crm_list_customers_v2(
  p_query text DEFAULT NULL,
  p_segment text DEFAULT 'all',
  p_sort text DEFAULT 'activity',
  p_page integer DEFAULT 1,
  p_page_size integer DEFAULT 25
)
RETURNS TABLE(
  id uuid,
  customer_code text,
  ci text,
  first_name text,
  last_name text,
  full_name text,
  phone text,
  email text,
  instagram text,
  created_at timestamptz,
  purchase_count bigint,
  total_spent numeric,
  last_purchase timestamptz,
  total_count bigint
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_query text := trim(COALESCE(p_query, ''));
  v_phone text := public.normalize_customer_phone(p_query);
  v_ci text := public.normalize_customer_ci(p_query);
  v_segment text := lower(trim(COALESCE(p_segment, 'all')));
  v_sort text := lower(trim(COALESCE(p_sort, 'activity')));
  v_offset integer := (GREATEST(COALESCE(p_page, 1), 1) - 1)
    * LEAST(GREATEST(COALESCE(p_page_size, 25), 1), 100);
BEGIN
  IF NOT public.crm_is_admin() THEN
    RAISE EXCEPTION 'No autorizado';
  END IF;

  RETURN QUERY
  WITH filtered AS (
    SELECT c.*
    FROM public.customer_profiles c
    WHERE c.deactivated_at IS NULL
      AND (
        v_query = ''
        OR c.full_name ILIKE '%' || v_query || '%'
        OR c.customer_code ILIKE '%' || v_query || '%'
        OR c.email ILIKE '%' || v_query || '%'
        OR c.phone_normalized LIKE '%' || v_phone || '%'
        OR c.ci_normalized = v_ci
      )
  ), aggregates AS (
    SELECT
      s.customer_id,
      count(*)::bigint AS purchase_count,
      coalesce(sum(s.total), 0)::numeric AS total_spent,
      max(s.sale_date) AS last_purchase
    FROM public.sales s
    JOIN filtered c ON c.id = s.customer_id
    GROUP BY s.customer_id
  ), customers_with_activity AS (
    SELECT
      c.*,
      coalesce(a.purchase_count, 0)::bigint AS purchases,
      coalesce(a.total_spent, 0)::numeric AS spent,
      a.last_purchase AS last_activity
    FROM filtered c
    LEFT JOIN aggregates a ON a.customer_id = c.id
  ), segmented AS (
    SELECT *
    FROM customers_with_activity c
    WHERE CASE v_segment
      WHEN 'buyers' THEN c.purchases > 0
      WHEN 'repeat' THEN c.purchases >= 2
      WHEN 'without_purchases' THEN c.purchases = 0
      WHEN 'recent' THEN c.created_at >= now() - interval '30 days'
      ELSE true
    END
  )
  SELECT
    c.id,
    c.customer_code,
    c.ci,
    c.first_name,
    c.last_name,
    c.full_name,
    c.phone,
    c.email,
    c.instagram,
    c.created_at,
    c.purchases AS purchase_count,
    c.spent AS total_spent,
    c.last_activity AS last_purchase,
    count(*) OVER () AS total_count
  FROM segmented c
  ORDER BY
    CASE WHEN v_sort = 'spend' THEN c.spent END DESC NULLS LAST,
    CASE WHEN v_sort = 'purchases' THEN c.purchases END DESC NULLS LAST,
    CASE WHEN v_sort = 'registration' THEN c.created_at END DESC NULLS LAST,
    c.last_activity DESC NULLS LAST,
    c.created_at DESC
  LIMIT LEAST(GREATEST(COALESCE(p_page_size, 25), 1), 100)
  OFFSET v_offset;
END;
$$;

REVOKE ALL ON FUNCTION public.crm_list_customers_v2(text, text, text, integer, integer)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.crm_list_customers_v2(text, text, text, integer, integer)
  TO authenticated, service_role;
