import { supabase } from '../lib/supabase';
import type { Customer } from '../lib/types';

type CustomerRow = Customer & { total_count?: number };
export type CustomerSegment = 'all' | 'buyers' | 'repeat' | 'without_purchases' | 'recent';
export type CustomerSort = 'activity' | 'spend' | 'purchases' | 'registration';

export const customerService = {
  async search(query: string): Promise<Customer[]> {
    const { data, error } = await supabase.rpc('search_customers', { p_query: query, p_limit: 20 });
    if (error) throw error;
    return (data || []) as Customer[];
  },

  async create(input: Pick<Customer, 'first_name' | 'last_name' | 'phone' | 'email' | 'instagram'>): Promise<Customer> {
    const { data, error } = await supabase.rpc('create_customer', {
      p_first_name: input.first_name || null,
      p_last_name: input.last_name || null,
      p_phone: input.phone || null,
      p_email: input.email || null,
      p_instagram: input.instagram || null,
    });
    if (error) throw error;
    return data as Customer;
  },

  async list(
    query: string,
    page: number,
    pageSize = 25,
    segment: CustomerSegment = 'all',
    sort: CustomerSort = 'activity',
  ): Promise<{ customers: Customer[]; total: number }> {
    const { data, error } = await supabase.rpc('crm_list_customers_v2', {
      p_query: query || null,
      p_segment: segment,
      p_sort: sort,
      p_page: page,
      p_page_size: pageSize,
    });
    // Mantiene el CRM operable mientras se aplica la migración en Supabase.
    if (error?.code === 'PGRST202') {
      const legacy = await supabase.rpc('crm_list_customers', {
        p_query: query || null, p_page: page, p_page_size: pageSize,
      });
      if (legacy.error) throw legacy.error;
      const legacyRows = (legacy.data || []) as CustomerRow[];
      return { customers: legacyRows, total: Number(legacyRows[0]?.total_count || 0) };
    }
    if (error) throw error;
    const rows = (data || []) as CustomerRow[];
    return { customers: rows, total: Number(rows[0]?.total_count || 0) };
  },

  async detail(customerId: string): Promise<unknown> {
    const { data, error } = await supabase.rpc('crm_customer_detail', { p_customer_id: customerId });
    if (error) throw error;
    return data;
  },
};
