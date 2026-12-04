import { useEffect, useMemo, useState } from 'react';
import { apiRequest } from '../lib/api';

const reasons = [
  'Violation of Community Guidelines', 'Fraudulent or Suspicious Activity',
  'Harassment or Inappropriate Behavior', 'False or Misleading Information',
  'Multiple User Reports', 'Payment-Related Violation', 'Misuse of the Platform',
  'Security or Account Safety Concern', 'Other',
];
const durations = [
  ['24 Hours', 24], ['3 Days', 72], ['7 Days', 168], ['14 Days', 336], ['30 Days', 720],
];
const localInput = date => {
  const value = new Date(date); value.setMinutes(value.getMinutes() - value.getTimezoneOffset());
  return value.toISOString().slice(0, 16);
};
const format = value => value ? new Date(value).toLocaleString() : 'Permanent';

export default function SuspensionModal({ user, onClose, onChanged }) {
  const existing = user?.suspension;
  const [reason, setReason] = useState(existing?.reasonCategory || reasons[0]);
  const [customReason, setCustomReason] = useState(existing?.reasonCategory === 'Other' ? existing.reason : '');
  const [note, setNote] = useState(existing?.note || '');
  const [permanent, setPermanent] = useState(existing?.permanent === true);
  const [recoveryAt, setRecoveryAt] = useState(existing?.recoveryAt ? localInput(existing.recoveryAt) : localInput(new Date(Date.now() + 24 * 60 * 60 * 1000)));
  const [confirming, setConfirming] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [history, setHistory] = useState([]);

  useEffect(() => { if (existing) apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/suspensions`).then(result => setHistory(result.items || [])).catch(() => {}); }, [user?.id]);
  const effectiveReason = reason === 'Other' ? customReason.trim() : reason;
  const body = useMemo(() => ({ reason, customReason, note, permanent, recoveryAt: permanent ? null : new Date(recoveryAt).toISOString() }), [reason, customReason, note, permanent, recoveryAt]);
  if (!user) return null;
  const valid = effectiveReason && (permanent || new Date(recoveryAt) > new Date());
  const submit = async () => {
    setSaving(true); setError('');
    try {
      const path = `/api/admin/users/${encodeURIComponent(user.id)}/suspension`;
      const result = await apiRequest(path, { method: existing ? 'PATCH' : 'POST', body: JSON.stringify(body) });
      onChanged(result.item); onClose();
    } catch (failure) { setError(failure.message); } finally { setSaving(false); }
  };
  const lift = async () => {
    if (!window.confirm(`Lift the suspension for ${user.name}?`)) return;
    setSaving(true); setError('');
    try { const result = await apiRequest(`/api/admin/users/${encodeURIComponent(user.id)}/suspension`, { method: 'DELETE' }); onChanged(result.item); onClose(); }
    catch (failure) { setError(failure.message); } finally { setSaving(false); }
  };
  return <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-950/45 p-4" role="dialog" aria-modal="true">
    <div className="max-h-[92vh] w-full max-w-2xl overflow-y-auto rounded-2xl bg-white p-6 shadow-2xl">
      <div className="flex items-start justify-between gap-4"><div><h2 className="text-xl font-semibold text-slate-900">{existing ? 'Manage suspension' : 'Suspend account'}</h2><p className="mt-1 text-sm text-slate-600">{user.name} · {user.role}</p></div><button type="button" onClick={onClose} className="text-sm text-slate-600">Close</button></div>
      {!confirming ? <div className="mt-5 space-y-4">
        <label className="block text-sm font-medium">Suspension reason<select value={reason} onChange={event => setReason(event.target.value)} className="mt-1 w-full rounded-lg border p-2">{reasons.map(item => <option key={item}>{item}</option>)}</select></label>
        {reason === 'Other' && <label className="block text-sm font-medium">Custom reason<input value={customReason} maxLength="300" onChange={event => setCustomReason(event.target.value)} className="mt-1 w-full rounded-lg border p-2" /></label>}
        <label className="block text-sm font-medium">Additional admin note<textarea value={note} maxLength="5000" onChange={event => setNote(event.target.value)} className="mt-1 min-h-24 w-full rounded-lg border p-2" /></label>
        <div><p className="text-sm font-medium">Duration</p><div className="mt-2 flex flex-wrap gap-2">{durations.map(([label, hours]) => <button key={label} type="button" onClick={() => { setPermanent(false); setRecoveryAt(localInput(new Date(Date.now() + hours * 3600000))); }} className="rounded-lg border px-3 py-2 text-sm">{label}</button>)}<button type="button" onClick={() => setPermanent(true)} className="rounded-lg border px-3 py-2 text-sm">Permanent Suspension</button></div></div>
        {!permanent && <label className="block text-sm font-medium">Recovery date and time<input type="datetime-local" value={recoveryAt} min={localInput(new Date())} onChange={event => setRecoveryAt(event.target.value)} className="mt-1 block rounded-lg border p-2" /></label>}
        {error && <p className="text-sm text-red-600">{error}</p>}
        <div className="flex justify-between gap-3"><>{existing && <button type="button" disabled={saving} onClick={lift} className="rounded-lg border border-emerald-300 px-4 py-2 text-sm font-medium text-emerald-700">Lift suspension</button>}</><div className="ml-auto flex gap-3"><button type="button" onClick={onClose} className="rounded-lg border px-4 py-2 text-sm">Cancel</button><button type="button" disabled={!valid} onClick={() => setConfirming(true)} className="rounded-lg bg-red-600 px-4 py-2 text-sm font-medium text-white disabled:opacity-50">Review suspension</button></div></div>
      </div> : <div className="mt-5 space-y-4"><h3 className="font-semibold">Confirm account suspension</h3><dl className="space-y-2 text-sm"><div><dt className="text-slate-500">User</dt><dd>{user.name} ({user.role})</dd></div><div><dt className="text-slate-500">Reason</dt><dd>{effectiveReason}</dd></div><div><dt className="text-slate-500">Additional note</dt><dd>{note || 'None'}</dd></div><div><dt className="text-slate-500">Starts</dt><dd>{new Date().toLocaleString()}</dd></div><div><dt className="text-slate-500">Recovery</dt><dd>{permanent ? 'Permanent suspension' : format(recoveryAt)}</dd></div></dl>{error && <p className="text-sm text-red-600">{error}</p>}<div className="flex justify-end gap-3"><button type="button" onClick={() => setConfirming(false)} className="rounded-lg border px-4 py-2 text-sm">Back</button><button type="button" disabled={saving} onClick={submit} className="rounded-lg bg-red-600 px-4 py-2 text-sm font-medium text-white">{saving ? 'Saving…' : existing ? 'Update suspension' : 'Suspend account'}</button></div></div>}
      {history.length > 0 && <div className="mt-6 border-t pt-4"><h3 className="font-semibold">Suspension history</h3><ul className="mt-2 space-y-2 text-sm">{history.map(item => <li key={item.id} className="rounded bg-slate-50 p-2"><span className="font-medium">{item.action}</span> · {item.reason || item.prior?.reason || '—'} · {format(item.occurredAt)}{item.performedByEmail ? ` by ${item.performedByEmail}` : ''}</li>)}</ul></div>}
    </div>
  </div>;
}
