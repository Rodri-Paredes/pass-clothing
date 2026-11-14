import { useCallback, useEffect, useMemo, useState } from 'react';
import { ArrowDownUp, ChevronLeft, ChevronRight, Plus, Search, ShoppingBag, SlidersHorizontal, UsersRound } from 'lucide-react';
import Card from '../components/ui/Card';
import Button from '../components/ui/Button';
import Input from '../components/ui/Input';
import Modal from '../components/ui/Modal';
import { customerService, type CustomerSegment, type CustomerSort } from '../services/customerService';
import type { Customer } from '../lib/types';
import { fmtMoney } from '../lib/formatters';

const nameOf = (customer: Customer) => customer.full_name || [customer.first_name, customer.last_name].filter(Boolean).join(' ') || 'Sin nombre';
const dateOf = (value?: string | null) => value ? new Date(value).toLocaleDateString('es-BO', { timeZone: 'America/La_Paz' }) : '—';
const money = (amount?: number | null) => `Bs. ${fmtMoney(amount || 0)}`;

interface CustomerDetail {
  customer: Customer;
  purchase_count: number;
  total_spent: number;
  last_purchase: string | null;
  sales: Array<{ id: string; total: number; sale_date: string; payment_type: string }>;
}

const segments: Array<{ value: CustomerSegment; label: string }> = [
  { value: 'all', label: 'Todos' },
  { value: 'buyers', label: 'Con compras' },
  { value: 'repeat', label: 'Recurrentes' },
  { value: 'without_purchases', label: 'Sin compras' },
  { value: 'recent', label: 'Nuevos (30 días)' },
];

const sortOptions: Array<{ value: CustomerSort; label: string }> = [
  { value: 'activity', label: 'Última actividad' },
  { value: 'spend', label: 'Mayor gasto' },
  { value: 'purchases', label: 'Más compras' },
  { value: 'registration', label: 'Registro reciente' },
];

function customerState(customer: Customer) {
  const purchases = Number(customer.purchase_count || 0);
  if (purchases >= 2) return { label: 'Recurrente', className: 'bg-violet-50 text-violet-700 ring-violet-100' };
  if (purchases === 1) return { label: '1 compra', className: 'bg-emerald-50 text-emerald-700 ring-emerald-100' };
  return { label: 'Sin compras', className: 'bg-surface-100 text-surface-600 ring-surface-200' };
}

export default function CustomersPage() {
  const [query, setQuery] = useState('');
  const [segment, setSegment] = useState<CustomerSegment>('all');
  const [sort, setSort] = useState<CustomerSort>('activity');
  const [page, setPage] = useState(1);
  const [rows, setRows] = useState<Customer[]>([]);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(true);
  const [selected, setSelected] = useState<CustomerDetail | null>(null);
  const [showCreate, setShowCreate] = useState(false);
  const [form, setForm] = useState({ first_name: '', last_name: '', phone: '', email: '', instagram: '' });
  const pageSize = 25;

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const result = await customerService.list(query, page, pageSize, segment, sort);
      setRows(result.customers);
      setTotal(result.total);
    } finally {
      setLoading(false);
    }
  }, [query, page, segment, sort]);

  useEffect(() => {
    const timeout = window.setTimeout(load, 250);
    return () => window.clearTimeout(timeout);
  }, [load]);

  const openDetail = async (customer: Customer) => setSelected(await customerService.detail(customer.id) as CustomerDetail);
  const create = async (event: React.FormEvent) => {
    event.preventDefault();
    await customerService.create(form);
    setShowCreate(false);
    setForm({ first_name: '', last_name: '', phone: '', email: '', instagram: '' });
    await load();
  };

  const pageSpend = useMemo(() => rows.reduce((sum, customer) => sum + Number(customer.total_spent || 0), 0), [rows]);
  const pageRepeat = useMemo(() => rows.filter((customer) => Number(customer.purchase_count || 0) >= 2).length, [rows]);
  const pages = Math.max(1, Math.ceil(total / pageSize));
  const activeSegment = segments.find((item) => item.value === segment)?.label || 'Todos';

  return (
    <div className="space-y-6">
      <header className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold tracking-tight text-surface-900">Clientes</h1>
          <p className="mt-1 text-sm text-surface-500">Encuentra clientes, revisa su actividad y vuelve a contactarlos a tiempo.</p>
        </div>
        <Button onClick={() => setShowCreate(true)} icon={<Plus className="h-4 w-4" />}>Nuevo cliente</Button>
      </header>

      <section className="grid gap-3 sm:grid-cols-3" aria-label="Resumen de clientes mostrados">
        <Card padding="sm" className="border-surface-200">
          <div className="flex items-center gap-3">
            <span className="grid h-9 w-9 place-items-center rounded-lg bg-brand-50 text-brand-700"><UsersRound className="h-4 w-4" /></span>
            <div><p className="text-xs text-surface-500">Resultados</p><p className="text-lg font-semibold text-surface-900">{total}</p></div>
          </div>
        </Card>
        <Card padding="sm" className="border-surface-200">
          <div className="flex items-center gap-3">
            <span className="grid h-9 w-9 place-items-center rounded-lg bg-emerald-50 text-emerald-700"><ShoppingBag className="h-4 w-4" /></span>
            <div><p className="text-xs text-surface-500">Gasto en esta página</p><p className="text-lg font-semibold text-surface-900">{money(pageSpend)}</p></div>
          </div>
        </Card>
        <Card padding="sm" className="border-surface-200">
          <div className="flex items-center gap-3">
            <span className="grid h-9 w-9 place-items-center rounded-lg bg-violet-50 text-violet-700"><ArrowDownUp className="h-4 w-4" /></span>
            <div><p className="text-xs text-surface-500">Recurrentes en esta página</p><p className="text-lg font-semibold text-surface-900">{pageRepeat}</p></div>
          </div>
        </Card>
      </section>

      <Card padding="none" className="overflow-hidden">
        <div className="border-b border-surface-200 p-4 sm:p-5">
          <div className="flex flex-col gap-4 xl:flex-row xl:items-end xl:justify-between">
            <div className="w-full max-w-xl">
              <label htmlFor="customer-search" className="mb-2 block text-sm font-medium text-surface-700">Buscar cliente</label>
              <Input id="customer-search" value={query} onChange={(event) => { setQuery(event.target.value); setPage(1); }} placeholder="Nombre, código PASS, celular, CI o email" prefix={<Search className="h-4 w-4" />} />
            </div>
            <label className="block min-w-52 text-sm font-medium text-surface-700">
              <span className="mb-2 flex items-center gap-2"><ArrowDownUp className="h-4 w-4 text-surface-400" /> Ordenar por</span>
              <select value={sort} onChange={(event) => { setSort(event.target.value as CustomerSort); setPage(1); }} className="h-10 w-full rounded-lg border border-surface-300 bg-white px-3 text-sm font-normal text-surface-800 outline-none transition focus:border-brand-500 focus:ring-2 focus:ring-brand-100">
                {sortOptions.map((option) => <option key={option.value} value={option.value}>{option.label}</option>)}
              </select>
            </label>
          </div>
          <div className="mt-5 flex flex-wrap items-center gap-2" aria-label="Filtros de clientes">
            <span className="mr-1 inline-flex items-center gap-2 text-xs font-medium text-surface-500"><SlidersHorizontal className="h-3.5 w-3.5" /> Filtrar</span>
            {segments.map((item) => (
              <button key={item.value} type="button" onClick={() => { setSegment(item.value); setPage(1); }} className={`rounded-full px-3 py-1.5 text-xs font-medium transition ${segment === item.value ? 'bg-surface-900 text-white shadow-sm' : 'bg-surface-100 text-surface-600 hover:bg-surface-200'}`}>
                {item.label}
              </button>
            ))}
          </div>
        </div>

        <div className="flex items-center justify-between border-b border-surface-100 bg-surface-50 px-4 py-2.5 text-xs text-surface-500 sm:px-5">
          <span>{loading ? 'Actualizando clientes…' : `${total} resultado${total === 1 ? '' : 's'}`}</span>
          <span>{activeSegment}</span>
        </div>

        <div className="overflow-x-auto">
          <table className="min-w-[820px] w-full text-sm">
            <thead className="border-b border-surface-200 bg-white text-left text-xs font-medium text-surface-500">
              <tr><th className="px-4 py-3 sm:px-5">Cliente</th><th className="px-4 py-3">Contacto</th><th className="px-4 py-3">Estado</th><th className="px-4 py-3 text-right">Compras</th><th className="px-4 py-3 text-right">Gasto</th><th className="px-4 py-3 sm:px-5">Última actividad</th></tr>
            </thead>
            <tbody className="divide-y divide-surface-100">
              {rows.map((customer) => {
                const state = customerState(customer);
                return <tr key={customer.id} onClick={() => openDetail(customer)} className="cursor-pointer bg-white transition-colors hover:bg-brand-50/40">
                  <td className="px-4 py-3.5 sm:px-5"><p className="font-medium text-surface-900">{nameOf(customer)}</p><p className="mt-0.5 font-mono text-xs text-surface-400">{customer.customer_code}</p></td>
                  <td className="px-4 py-3.5"><p className="text-surface-700">{customer.phone || 'Sin celular'}</p><p className="mt-0.5 max-w-52 truncate text-xs text-surface-400">{customer.email || 'Sin email'}</p></td>
                  <td className="px-4 py-3.5"><span className={`inline-flex rounded-full px-2.5 py-1 text-xs font-medium ring-1 ring-inset ${state.className}`}>{state.label}</span></td>
                  <td className="px-4 py-3.5 text-right font-medium text-surface-800">{Number(customer.purchase_count || 0)}</td>
                  <td className="px-4 py-3.5 text-right font-medium text-surface-800">{money(customer.total_spent)}</td>
                  <td className="px-4 py-3.5 text-surface-600 sm:px-5">{dateOf(customer.last_purchase)}</td>
                </tr>;
              })}
              {!loading && rows.length === 0 && <tr><td colSpan={6} className="px-4 py-14 text-center"><p className="font-medium text-surface-700">No hay clientes con este filtro.</p><p className="mt-1 text-sm text-surface-500">Prueba con otra búsqueda o cambia el filtro.</p></td></tr>}
            </tbody>
          </table>
        </div>

        <div className="flex flex-wrap items-center justify-between gap-3 border-t border-surface-200 px-4 py-4 text-sm text-surface-600 sm:px-5">
          <span>Página {page} de {pages}</span>
          <div className="flex items-center gap-2"><Button variant="outline" size="sm" disabled={page <= 1} onClick={() => setPage(page - 1)} icon={<ChevronLeft className="h-4 w-4" />}>Anterior</Button><Button variant="outline" size="sm" disabled={page >= pages} onClick={() => setPage(page + 1)} iconRight={<ChevronRight className="h-4 w-4" />}>Siguiente</Button></div>
        </div>
      </Card>

      <Modal isOpen={!!selected} onClose={() => setSelected(null)} title="Ficha del cliente" size="lg">
        {selected && <div className="space-y-5 p-6">
          <div className="grid grid-cols-2 gap-3 text-sm"><p><b>{selected.customer.customer_code}</b></p><p>Registro: {dateOf(selected.customer.created_at)}</p><p>Teléfono: {selected.customer.phone || '—'}</p><p>Email: {selected.customer.email || '—'}</p><p>Instagram: {selected.customer.instagram || '—'}</p></div>
          <div className="grid grid-cols-3 gap-3"><Card padding="sm"><p className="text-xs text-surface-500">Compras</p><p className="text-lg font-bold">{selected.purchase_count}</p></Card><Card padding="sm"><p className="text-xs text-surface-500">Gasto acumulado</p><p className="text-lg font-bold">{money(selected.total_spent)}</p></Card><Card padding="sm"><p className="text-xs text-surface-500">Última compra</p><p className="text-sm font-bold">{dateOf(selected.last_purchase)}</p></Card></div>
          <div><h3 className="mb-2 font-semibold">Historial de compras</h3>{selected.sales.length ? <div className="space-y-2">{selected.sales.map((sale) => <div key={sale.id} className="flex justify-between rounded border p-3 text-sm"><span>{dateOf(sale.sale_date)} · {sale.payment_type}</span><b>{money(sale.total)}</b></div>)}</div> : <p className="text-sm text-surface-500">Aún no tiene compras asociadas.</p>}</div>
        </div>}
      </Modal>

      <Modal isOpen={showCreate} onClose={() => setShowCreate(false)} title="Nuevo cliente">
        <form onSubmit={create} className="space-y-4 p-6"><Input label="Nombre" required value={form.first_name} onChange={event => setForm({ ...form, first_name: event.target.value })}/><Input label="Apellido" value={form.last_name} onChange={event => setForm({ ...form, last_name: event.target.value })}/><Input label="Teléfono" value={form.phone} onChange={event => setForm({ ...form, phone: event.target.value })}/><Input label="Email" type="email" value={form.email} onChange={event => setForm({ ...form, email: event.target.value })}/><Input label="Instagram" value={form.instagram} onChange={event => setForm({ ...form, instagram: event.target.value })}/><div className="flex justify-end gap-2"><Button type="button" variant="outline" onClick={() => setShowCreate(false)}>Cancelar</Button><Button type="submit">Crear cliente</Button></div></form>
      </Modal>
    </div>
  );
}
