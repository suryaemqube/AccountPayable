import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import api from '../api/client';
import Layout from '../components/Layout';
import { StatusBadge, PaymentBadge, fmt, fmtDate, toDateInputValue } from '../components/Helpers';
import { VS } from '../constants/voucherStatus';
import { useAuth } from '../context/AuthContext';
import toast from 'react-hot-toast';

const STATUS_OPTIONS = [
  { value: 'all',              label: 'All' },
  { value: VS.ASSIGNED,        label: 'Assigned' },
  { value: VS.APPROVED,        label: 'Approved' },
  { value: VS.REVIEWED,        label: 'Reviewed' },
  { value: VS.EXPORTED,        label: 'Exported' },
  { value: VS.READY_TO_REMIT,  label: 'Ready to Remit' },
  { value: VS.PAID,            label: 'Paid' },
  { value: VS.REJECTED,        label: 'Rejected' },
];

const inp = { border:'1px solid var(--border)', borderRadius:8, padding:'7px 12px', fontSize:13, background:'var(--bg)', color:'var(--text)', outline:'none', fontFamily:'inherit' };

const DUE_PRESETS = [
  { value: '',         label: 'Due: Any' },
  { value: 'overdue',  label: 'Overdue' },
  { value: 'today',    label: 'Due Today' },
  { value: 'tomorrow', label: 'Due Tomorrow' },
  { value: 'next7',    label: 'Next 7 Days' },
  { value: 'custom',   label: 'Custom' },
];

function duePresetRange(preset) {
  const today = new Date();
  const addDays = n => { const d = new Date(today); d.setDate(d.getDate() + n); return toDateInputValue(d); };
  switch (preset) {
    case 'overdue':  return ['', addDays(-1)];
    case 'today':    return [toDateInputValue(today), toDateInputValue(today)];
    case 'tomorrow': return [addDays(1), addDays(1)];
    case 'next7':    return [toDateInputValue(today), addDays(7)];
    default:         return ['', ''];
  }
}

function getDueSeverity(due_date) {
  if (!due_date) return null;
  const today    = new Date(); today.setHours(0,0,0,0);
  const due      = new Date(due_date); due.setHours(0,0,0,0);
  const daysLeft = Math.round((due - today) / 86400000);
  if (daysLeft < 0)  return { daysLeft, label: `Overdue ${Math.abs(daysLeft)}d`, color: '#dc2626', bg: '#fef2f2' };
  if (daysLeft === 0) return { daysLeft, label: 'Due TODAY',    color: '#dc2626', bg: '#fef2f2' };
  if (daysLeft === 1) return { daysLeft, label: 'Due tomorrow', color: '#d97706', bg: '#fff7ed' };
  if (daysLeft <= 5)  return { daysLeft, label: `Due in ${daysLeft}d`, color: '#ca8a04', bg: '#fefce8' };
  return null; // not urgent
}

export default function ManagerDashboard() {
  const { user } = useAuth();
  const [vouchers, setVouchers] = useState([]);
  const [loading, setLoading] = useState(true);
  const [filterStatus, setFilterStatus] = useState(VS.ASSIGNED);
  const [search, setSearch] = useState('');
  const [filterDuePreset, setFilterDuePreset] = useState('');
  const [filterDueFrom, setFilterDueFrom] = useState('');
  const [filterDueTo, setFilterDueTo]     = useState('');
  const nav = useNavigate();
  const basePath = user?.role === 'approver' ? '/approver' : '/manager';

  useEffect(() => {
    api.get('/vouchers')
      .then(r => {
        // Manager is already scoped server-side to their own vouchers; approver
        // sees all vouchers by default (needed for verify/final-approval), so
        // scope to "assigned to me" here too — this page is only "my" queue.
        const mine = (r.data.vouchers || []).filter(v => v.assigned_to === user?.id);
        setVouchers(mine);
      })
      .catch(() => toast.error('Failed to load'))
      .finally(() => setLoading(false));
  }, [user?.id]);

  const pending  = vouchers.filter(v => v.status === VS.ASSIGNED);
  const dueSoon  = pending.filter(v => getDueSeverity(v.due_date) !== null);
  const filtered = vouchers.filter(v => {
    if (filterStatus !== 'all' && v.status !== filterStatus) return false;
    if (search) {
      const q = search.toLowerCase();
      const hit = (v.voucher_no || '').toLowerCase().includes(q)
        || (v.tally_vch_no || '').toLowerCase().includes(q)
        || (v.supplier_name || '').toLowerCase().includes(q)
        || (v.invoice_no || '').toLowerCase().includes(q)
        || (v.bill_ref_no || '').toLowerCase().includes(q);
      if (!hit) return false;
    }
    if (filterDueFrom || filterDueTo) {
      const due = toDateInputValue(v.due_date);
      if (!due) return false;
      if (filterDueFrom && due < filterDueFrom) return false;
      if (filterDueTo   && due > filterDueTo)   return false;
    }
    return true;
  });

  function handleDuePreset(value) {
    setFilterDuePreset(value);
    if (value === 'custom') return;
    const [f, t] = duePresetRange(value);
    setFilterDueFrom(f);
    setFilterDueTo(t);
  }

  return (
    <Layout>
      <div style={{ padding: 28 }}>
        <div style={{ display: 'flex', alignItems: 'start', justifyContent: 'start', marginBottom: 24, flexWrap: 'wrap', gap: 100 }}>
          <div>
            <h1 style={{ fontSize: 22, fontWeight: 600, marginBottom: 2 }}>My Approval Queue</h1>
            <div style={{ color: 'var(--text3)', fontSize: 13 }}>{pending.length} voucher{pending.length !== 1 ? 's' : ''} awaiting your review</div>
          </div>
        </div>

        {/* ── Search & due-date filter ── */}
        <div style={{ display: 'flex', gap: 10, marginBottom: 16, flexWrap: 'nowrap', alignItems: 'center' }}>
          <input style={{ ...inp, flex: '0 0 220px' }}
            placeholder="Search voucher no., supplier, bill ref…"
            value={search} onChange={e => setSearch(e.target.value)} />
          <select style={{ ...inp, flex: '0 0 170px' }} value={filterStatus} onChange={e => setFilterStatus(e.target.value)}>
            {STATUS_OPTIONS.map(o => <option key={o.value} value={o.value}>{o.label}</option>)}
          </select>
          <select style={{ ...inp, flex: '0 0 150px' }} value={filterDuePreset}
            onChange={e => handleDuePreset(e.target.value)}>
            {DUE_PRESETS.map(p => <option key={p.value} value={p.value}>{p.label}</option>)}
          </select>
          {filterDuePreset === 'custom' && (
            <>
              <input type="date" style={inp} value={filterDueFrom} onChange={e => setFilterDueFrom(e.target.value)} />
              <span style={{ fontSize: 12, color: 'var(--text3)' }}>–</span>
              <input type="date" style={inp} value={filterDueTo} onChange={e => setFilterDueTo(e.target.value)} />
            </>
          )}
          {(search || filterDuePreset !== '') && (
            <button className="btn" onClick={() => { setSearch(''); handleDuePreset(''); }} style={{ whiteSpace: 'nowrap' }}>✕ Clear</button>
          )}
        </div>

        {/* ── Due-soon alert strip ── */}
        {dueSoon.length > 0 && (
          <div style={{ background: '#fef2f2', border: '1px solid #fca5a5', borderRadius: 10, padding: '12px 18px',
            marginBottom: 20, display: 'flex', alignItems: 'center', gap: 10 }}>
            <span style={{ fontSize: 20 }}>⚠️</span>
            <div>
              <div style={{ fontWeight: 600, color: '#dc2626', fontSize: 14 }}>
                {dueSoon.length} voucher{dueSoon.length > 1 ? 's' : ''} need urgent attention
              </div>
              <div style={{ fontSize: 12, color: '#b91c1c', marginTop: 2 }}>
                {dueSoon.map(v => {
                  const sev = getDueSeverity(v.due_date);
                  return `${v.supplier_name || 'Voucher'} (${sev.label})`;
                }).join(' · ')}
              </div>
            </div>
          </div>
        )}

        {filtered.length > 0 && (
          <div>
            <div className="card">
              <div className="table-wrap">
                <table>
                  <thead>
                    <tr><th>Voucher No.</th><th>Bill Ref No.</th><th>Supplier</th><th>Bill Date</th><th>Amount</th><th>Due Date</th><th>Payment (SalesPro)</th><th>Status</th><th>Created By</th><th></th></tr>
                  </thead>
                  <tbody>
                    {filtered.map(v => {
                      const sev = v.status === VS.ASSIGNED ? getDueSeverity(v.due_date) : null;
                      return (
                        <tr key={v.id} style={{ cursor: 'pointer', background: sev ? sev.bg : undefined }}
                          onClick={() => nav(`${basePath}/vouchers/${v.id}`)}>
                          <td><span className="mono">{v.voucher_no || v.tally_vch_no || '—'}</span></td>
                          <td><span className="mono">{v.invoice_no || v.bill_ref_no || '—'}</span></td>
                          <td style={{ fontWeight: 500 }}>{v.supplier_name || '—'}</td>
                          <td>{fmtDate(v.bill_invoice_date)}</td>
                          <td>
                            <span className="mono">{fmt(v.amount)}</span>
                          </td>
                          <td>
                            {v.due_date ? (
                              <span style={{ color: sev ? sev.color : 'inherit', fontWeight: sev ? 600 : 400 }}>
                                {fmtDate(v.due_date)}
                                {sev && (
                                  <span style={{ marginLeft: 6, fontSize: 11, background: sev.color, color: '#fff',
                                    padding: '1px 6px', borderRadius: 99 }}>
                                    {sev.label}
                                  </span>
                                )}
                              </span>
                            ) : '—'}
                          </td>
                          <td><PaymentBadge status={v.payment_status} /></td>
                          <td><StatusBadge status={v.status} /></td>
                          <td>{v.created_by_name || '—'}</td>
                          <td>
                            <button className={`btn btn-sm ${v.status === VS.ASSIGNED ? 'btn-primary' : ''}`}
                              onClick={e => { e.stopPropagation(); nav(`${basePath}/vouchers/${v.id}`); }}>
                              {v.status === VS.ASSIGNED ? 'Review' : 'View'}
                            </button>
                          </td>
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            </div>
          </div>
        )}

        {!loading && filtered.length === 0 && vouchers.length > 0 && (
          <div style={{ padding: 60, textAlign: 'center', color: 'var(--text3)' }}>
            <div style={{ fontSize: 32, marginBottom: 12 }}>🔍</div>
            <div style={{ fontWeight: 500 }}>No vouchers match the current filters</div>
          </div>
        )}

        {loading && <div style={{ padding: 40, textAlign: 'center', color: 'var(--text3)' }}>Loading…</div>}
        {!loading && vouchers.length === 0 && (
          <div style={{ padding: 60, textAlign: 'center', color: 'var(--text3)' }}>
            <div style={{ fontSize: 32, marginBottom: 12 }}>✓</div>
            <div style={{ fontWeight: 500 }}>No vouchers assigned to you yet</div>
          </div>
        )}
      </div>
    </Layout>
  );
}
