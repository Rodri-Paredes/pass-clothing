import { useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';

type Request = { id: string; amount: number; status: string; recipient_name: string; sender_name: string; gift_message: string; receipt_path: string | null; created_at: string };

export default function GiftCardRequestsPage() {
  const [requests, setRequests] = useState<Request[]>([]);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState<string | null>(null);
  const load = async () => { const { data, error: e } = await supabase.rpc('gift_card_admin_requests'); if (e) throw e; setRequests((data ?? []) as Request[]); };
  useEffect(() => { load().catch(e => setError(e.message)); }, []);
  const review = async (row: Request, approve: boolean) => {
    const reason = approve ? '' : window.prompt('Motivo del rechazo');
    if (!approve && !reason?.trim()) return;
    setBusy(row.id); setError('');
    try { const { error: e } = approve ? await supabase.rpc('gift_card_approve_request', { p_id: row.id }) : await supabase.rpc('gift_card_reject_request', { p_id: row.id, p_reason: reason }); if (e) throw e; await load(); }
    catch (e) { setError(e instanceof Error ? e.message : 'No se pudo revisar la solicitud.'); }
    finally { setBusy(null); }
  };
  const showReceipt = async (row: Request) => {
    if (!row.receipt_path) return;
    try { const { data, error: e } = await supabase.storage.from('gift-card-receipts').createSignedUrl(row.receipt_path, 120); if (e) throw e; if (data?.signedUrl) window.open(data.signedUrl, '_blank', 'noopener,noreferrer'); }
    catch (e) { setError(e instanceof Error ? e.message : 'No se pudo abrir el comprobante.'); }
  };
  return <main className="space-y-5"><h1 className="text-2xl font-bold">Gift cards</h1>{error && <p role="alert" className="text-red-600">{error}</p>}{requests.length === 0 && <p>Sin solicitudes.</p>}{requests.map(row=><article key={row.id} className="rounded-lg border bg-white p-5"><div className="flex flex-wrap justify-between gap-2"><div><p className="text-lg font-bold">Bs {Number(row.amount).toFixed(2)}</p><p>De {row.sender_name} para {row.recipient_name}</p><p className="text-sm text-gray-500">{new Date(row.created_at).toLocaleString('es-BO')} · {row.status}</p></div>{row.receipt_path && <button className="underline" onClick={()=>void showReceipt(row)}>Ver comprobante</button>}</div>{row.gift_message && <p className="mt-3 text-sm">{row.gift_message}</p>}{row.status==='pending' && <div className="mt-4 flex gap-3"><button disabled={!!busy} className="rounded bg-black px-4 py-2 text-white disabled:opacity-40" onClick={()=>void review(row,true)}>Aprobar</button><button disabled={!!busy} className="rounded border px-4 py-2 disabled:opacity-40" onClick={()=>void review(row,false)}>Rechazar</button></div>}</article>)}</main>;
}
