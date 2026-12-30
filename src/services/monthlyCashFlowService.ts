import { supabase } from '../lib/supabase';

export interface MonthlyCashFlow {
  income: number;
  expenses: number;
  net: number;
}

export interface CashFlowRange extends MonthlyCashFlow {
  totalExpenses: number;
}

export async function getCashFlowRange(branchId: string, start: string, end: string): Promise<CashFlowRange> {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(start) || !/^\d{4}-\d{2}-\d{2}$/.test(end) || start > end) {
    throw new Error('Período inválido');
  }
  const endExclusive = new Date(Date.parse(`${end}T00:00:00Z`) + 86400000).toISOString().slice(0, 10);
  let incomeCents = 0;
  let expenseCents = 0;
  let totalExpenseCents = 0;
  const pageSize = 1000;

  // Include both sale movements and manual movements exactly once.
  for (let offset = 0; ; offset += pageSize) {
    const { data, error } = await supabase
      .from('cash_movements')
      .select('id, movement_type, payment_type, amount, cash_registers!inner(branch_id)')
      .eq('cash_registers.branch_id', branchId)
      .or('payment_type.eq.EFECTIVO,movement_type.eq.EGRESO')
      .gte('created_at', `${start}T00:00:00-04:00`)
      .lt('created_at', `${endExclusive}T00:00:00-04:00`)
      .order('id')
      .range(offset, offset + pageSize - 1);
    if (error) throw error;
    const rows = data || [];
    for (const row of rows) {
      const cents = Math.round(Number(row.amount) * 100);
      if (row.movement_type === 'INGRESO' && row.payment_type === 'EFECTIVO') incomeCents += cents;
      if (row.movement_type === 'EGRESO') {
        totalExpenseCents += cents;
        if (row.payment_type === 'EFECTIVO') expenseCents += cents;
      }
    }
    if (rows.length < pageSize) break;
  }
  return {
    income: incomeCents / 100,
    expenses: expenseCents / 100,
    totalExpenses: totalExpenseCents / 100,
    net: (incomeCents - expenseCents) / 100
  };
}

export async function getMonthlyCashFlow(branchId: string, month: string): Promise<MonthlyCashFlow> {
  if (!/^\d{4}-(0[1-9]|1[0-2])$/.test(month)) throw new Error('Mes inválido');
  const [year, monthNumber] = month.split('-').map(Number);
  const lastDay = new Date(Date.UTC(year, monthNumber, 0)).getUTCDate();
  return getCashFlowRange(branchId, `${month}-01`, `${month}-${lastDay}`);
}
