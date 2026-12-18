-- Borrador local. No aplicar hasta integrar los permisos, recibos y ventas del ERP.
-- Los saldos solo se modifican desde operaciones transaccionales del servidor.
BEGIN;
CREATE TABLE public.gift_card_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL REFERENCES public.customer_profiles(id),
  amount numeric(12,2) NOT NULL CHECK (amount > 0),
  status text NOT NULL DEFAULT 'draft' CHECK (status IN ('draft','pending','approved','rejected','cancelled')),
  receipt_path text,
  reviewed_by uuid REFERENCES public.users(id),
  reviewed_at timestamptz,
  rejection_reason text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (status NOT IN ('pending','approved') OR receipt_path IS NOT NULL)
);
CREATE TABLE public.gift_cards (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  request_id uuid NOT NULL UNIQUE REFERENCES public.gift_card_requests(id),
  code_hash text NOT NULL UNIQUE,
  original_amount numeric(12,2) NOT NULL CHECK (original_amount > 0),
  balance numeric(12,2) NOT NULL CHECK (balance >= 0 AND balance <= original_amount),
  status text NOT NULL DEFAULT 'active' CHECK (status IN ('active','disabled')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE public.gift_card_transactions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  gift_card_id uuid NOT NULL REFERENCES public.gift_cards(id),
  amount numeric(12,2) NOT NULL CHECK (amount <> 0),
  sale_id uuid REFERENCES public.sales(id),
  actor_id uuid REFERENCES auth.users(id),
  request_key uuid NOT NULL UNIQUE,
  created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.gift_card_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gift_cards ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.gift_card_transactions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.gift_card_requests, public.gift_cards, public.gift_card_transactions FROM anon, authenticated;

-- Funciones de solicitudes y aprobación. Borrador para revisar en entorno de prueba.
ALTER TABLE public.gift_card_requests ADD COLUMN recipient_name text NOT NULL DEFAULT '';
ALTER TABLE public.gift_card_requests ADD COLUMN sender_name text NOT NULL DEFAULT '';
ALTER TABLE public.gift_card_requests ADD COLUMN gift_message text NOT NULL DEFAULT '';
ALTER TABLE public.gift_card_requests ADD COLUMN issued_code text;

CREATE OR REPLACE FUNCTION public.gift_card_create_request(p_amount numeric, p_recipient text, p_sender text, p_message text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE v_customer uuid; v_id uuid;
BEGIN
  SELECT id INTO v_customer FROM public.customer_profiles WHERE auth_user_id = auth.uid() AND deactivated_at IS NULL;
  IF v_customer IS NULL THEN RAISE EXCEPTION 'Inicia sesión para continuar'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 OR p_amount >= 10000000000 OR p_amount <> round(p_amount,2) THEN RAISE EXCEPTION 'Monto inválido'; END IF;
  IF length(coalesce(p_recipient,'')) > 60 OR length(coalesce(p_sender,'')) > 60 OR length(coalesce(p_message,'')) > 180 THEN RAISE EXCEPTION 'Texto demasiado largo'; END IF;
  INSERT INTO public.gift_card_requests(customer_id,amount,recipient_name,sender_name,gift_message)
    VALUES(v_customer,p_amount,coalesce(trim(p_recipient),''),coalesce(trim(p_sender),''),coalesce(trim(p_message),'')) RETURNING id INTO v_id;
  RETURN v_id;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_create_request(numeric,text,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_create_request(numeric,text,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.gift_card_submit_receipt(p_id uuid, p_path text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, storage AS $$
BEGIN
  IF auth.uid() IS NULL OR p_path NOT LIKE auth.uid()::text || '/' || p_id::text || '/%' THEN RAISE EXCEPTION 'Ruta de comprobante inválida'; END IF;
  IF NOT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id='gift-card-receipts' AND name=p_path) THEN RAISE EXCEPTION 'Comprobante no encontrado'; END IF;
  UPDATE public.gift_card_requests r SET receipt_path=p_path,status='pending'
   WHERE r.id=p_id AND r.status='draft' AND EXISTS (SELECT 1 FROM public.customer_profiles c WHERE c.id=r.customer_id AND c.auth_user_id=auth.uid());
  IF NOT FOUND THEN RAISE EXCEPTION 'Solicitud no disponible'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_submit_receipt(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_submit_receipt(uuid,text) TO authenticated;

-- No expone ni modifica saldos al cliente. La operación de venta y el canje
-- deben implementarse en una misma transacción antes de habilitar el producto.

CREATE OR REPLACE FUNCTION public.gift_card_approve_request(p_id uuid)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, extensions AS $$
DECLARE v_request public.gift_card_requests%ROWTYPE; v_code text; v_card uuid;
BEGIN
  IF NOT public.crew_is_admin() THEN RAISE EXCEPTION 'Solo administradores pueden aprobar solicitudes'; END IF;
  SELECT * INTO v_request FROM public.gift_card_requests WHERE id=p_id FOR UPDATE;
  IF NOT FOUND OR v_request.status <> 'pending' OR v_request.receipt_path IS NULL THEN RAISE EXCEPTION 'Solicitud pendiente no encontrada'; END IF;
  v_code := upper(encode(extensions.gen_random_bytes(16),'hex'));
  INSERT INTO public.gift_cards(request_id,code_hash,original_amount,balance)
    VALUES(p_id,encode(extensions.digest(v_code,'sha256'),'hex'),v_request.amount,v_request.amount) RETURNING id INTO v_card;
  UPDATE public.gift_card_requests SET status='approved',reviewed_by=auth.uid(),reviewed_at=now(),issued_code=v_code WHERE id=p_id;
  RETURN v_card;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_approve_request(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_approve_request(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.gift_card_my_requests()
RETURNS TABLE(id uuid,amount numeric,status text,recipient_name text,sender_name text,gift_message text,issued_code text,created_at timestamptz,balance numeric)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
 SELECT r.id,r.amount,r.status,r.recipient_name,r.sender_name,r.gift_message,r.issued_code,r.created_at,g.balance
 FROM public.gift_card_requests r JOIN public.customer_profiles c ON c.id=r.customer_id
 LEFT JOIN public.gift_cards g ON g.request_id=r.id
 WHERE c.auth_user_id=auth.uid() ORDER BY r.created_at DESC
$$;
REVOKE ALL ON FUNCTION public.gift_card_my_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_my_requests() TO authenticated;

CREATE OR REPLACE FUNCTION public.gift_card_admin_requests()
RETURNS TABLE(id uuid,amount numeric,status text,recipient_name text,sender_name text,gift_message text,receipt_path text,created_at timestamptz)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
 IF NOT public.crew_is_admin() THEN RAISE EXCEPTION 'Solo administradores'; END IF;
 RETURN QUERY SELECT r.id,r.amount,r.status,r.recipient_name,r.sender_name,r.gift_message,r.receipt_path,r.created_at
 FROM public.gift_card_requests r ORDER BY r.created_at DESC;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_admin_requests() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_admin_requests() TO authenticated;

CREATE OR REPLACE FUNCTION public.gift_card_reject_request(p_id uuid,p_reason text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
BEGIN
 IF NOT public.crew_is_admin() THEN RAISE EXCEPTION 'Solo administradores'; END IF;
 IF length(trim(coalesce(p_reason,''))) = 0 OR length(p_reason) > 500 THEN RAISE EXCEPTION 'Indica el motivo del rechazo'; END IF;
 UPDATE public.gift_card_requests SET status='rejected',reviewed_by=auth.uid(),reviewed_at=now(),rejection_reason=trim(p_reason)
 WHERE id=p_id AND status='pending';
 IF NOT FOUND THEN RAISE EXCEPTION 'Solicitud pendiente no encontrada'; END IF;
END $$;
REVOKE ALL ON FUNCTION public.gift_card_reject_request(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_reject_request(uuid,text) TO authenticated;

INSERT INTO storage.buckets (id,name,public,file_size_limit,allowed_mime_types)
 VALUES ('gift-card-receipts','gift-card-receipts',false,10485760,ARRAY['image/jpeg','image/png','image/webp','application/pdf'])
 ON CONFLICT (id) DO NOTHING;
CREATE OR REPLACE FUNCTION public.gift_card_can_upload(p_request text)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public AS $$
 SELECT EXISTS (SELECT 1 FROM public.gift_card_requests r JOIN public.customer_profiles c ON c.id=r.customer_id
                WHERE r.id::text=p_request AND c.auth_user_id=auth.uid() AND r.status='draft')
$$;
REVOKE ALL ON FUNCTION public.gift_card_can_upload(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.gift_card_can_upload(text) TO authenticated;
CREATE POLICY gift_card_receipt_upload ON storage.objects FOR INSERT TO authenticated WITH CHECK (
 bucket_id='gift-card-receipts' AND (storage.foldername(name))[1]=auth.uid()::text
 AND public.gift_card_can_upload((storage.foldername(name))[2])
);
CREATE POLICY gift_card_receipt_admin_read ON storage.objects FOR SELECT TO authenticated USING (
 bucket_id='gift-card-receipts' AND public.crew_is_admin()
);

-- Venta y débito ocurren en una única transacción. El pago se registra como
-- mixto y el importe de gift card se conserva separado del efectivo real.
CREATE OR REPLACE FUNCTION public.gift_card_create_sale(
 p_branch_id uuid, p_user_id uuid, p_items jsonb, p_discount_amount numeric,
 p_payment_details jsonb, p_notes text, p_sale_channel text, p_customer_id uuid,
 p_client_request_id uuid, p_code text, p_gift_amount numeric
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=public,extensions AS $$
DECLARE v_card public.gift_cards%ROWTYPE; v_sale jsonb; v_existing uuid; v_pay jsonb;
 v_cash numeric; v_qr numeric; v_bankcard numeric;
BEGIN
 PERFORM public.crm_assert_staff();
 IF p_user_id IS DISTINCT FROM auth.uid() OR p_client_request_id IS NULL THEN RAISE EXCEPTION 'Sesión o identificador de venta inválidos'; END IF;
 PERFORM pg_advisory_xact_lock(hashtext(p_client_request_id::text));
 SELECT id INTO v_existing FROM public.sales WHERE client_request_id=p_client_request_id;
 IF v_existing IS NOT NULL THEN
   IF NOT EXISTS (SELECT 1 FROM public.gift_card_transactions WHERE sale_id=v_existing AND request_key=p_client_request_id) THEN RAISE EXCEPTION 'Identificador ya utilizado'; END IF;
   RETURN jsonb_build_object('id',v_existing,'already_processed',true);
 END IF;
 IF p_gift_amount IS NULL OR p_gift_amount<=0 OR p_gift_amount<>round(p_gift_amount,2) THEN RAISE EXCEPTION 'Monto de gift card inválido'; END IF;
 SELECT * INTO v_card FROM public.gift_cards WHERE code_hash=encode(extensions.digest(upper(trim(coalesce(p_code,''))),'sha256'),'hex') FOR UPDATE;
 IF NOT FOUND OR v_card.status<>'active' OR v_card.balance < p_gift_amount THEN RAISE EXCEPTION 'Código inválido o saldo insuficiente'; END IF;
 v_cash:=coalesce((p_payment_details->>'efectivo')::numeric,0);
 v_qr:=coalesce((p_payment_details->>'qr')::numeric,0);
 v_bankcard:=coalesce((p_payment_details->>'tarjeta')::numeric,0);
 IF least(v_cash,v_qr,v_bankcard)<0 THEN RAISE EXCEPTION 'Importes de pago inválidos'; END IF;
 v_pay:=jsonb_build_object('efectivo',v_cash+p_gift_amount,'qr',v_qr,'tarjeta',v_bankcard);
 v_sale:=public.create_sale_atomic_v3(p_branch_id,p_user_id,p_items,'MIXTO',p_discount_amount,v_pay,p_notes,p_sale_channel,p_customer_id,p_client_request_id);
 UPDATE public.sales SET payment_details=jsonb_build_object('efectivo',v_cash,'qr',v_qr,'tarjeta',v_bankcard,'gift_card',p_gift_amount)
 WHERE id=(v_sale->>'id')::uuid;
 UPDATE public.gift_cards SET balance=balance-p_gift_amount WHERE id=v_card.id;
 INSERT INTO public.gift_card_transactions(gift_card_id,amount,sale_id,actor_id,request_key)
 VALUES(v_card.id,-p_gift_amount,(v_sale->>'id')::uuid,auth.uid(),p_client_request_id);
 RETURN v_sale || jsonb_build_object('gift_card_applied',p_gift_amount,'gift_card_balance',v_card.balance-p_gift_amount);
END $$;
REVOKE ALL ON FUNCTION public.gift_card_create_sale(uuid,uuid,jsonb,numeric,jsonb,text,text,uuid,uuid,text,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.gift_card_create_sale(uuid,uuid,jsonb,numeric,jsonb,text,text,uuid,uuid,text,numeric) TO authenticated;


-- No permitir que la edición normal de pagos borre un canje ya registrado.
CREATE OR REPLACE FUNCTION public.gift_card_protect_sale()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
BEGIN
 IF EXISTS (SELECT 1 FROM public.gift_card_transactions WHERE sale_id=OLD.id)
    AND (TG_OP='DELETE' OR NEW.payment_type IS DISTINCT FROM OLD.payment_type OR NEW.payment_details IS DISTINCT FROM OLD.payment_details) THEN
   RAISE EXCEPTION 'La venta tiene un canje de gift card y no admite editar el pago desde aquí';
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER protect_gift_card_sale BEFORE UPDATE OF payment_type,payment_details OR DELETE ON public.sales
 FOR EACH ROW EXECUTE FUNCTION public.gift_card_protect_sale();
COMMIT;
