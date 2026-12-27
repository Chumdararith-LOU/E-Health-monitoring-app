import { useMemo, useState, type RefObject } from 'react';
import { Link, useNavigate, useOutletContext } from 'react-router-dom';
import { isSameDay } from '../data/dates';
import { inRange, lastNDays, summarize } from '../data/stats';
import { fromKhmerDigits } from '../i18n';
import { useApp } from '../store/AppStore';
import { Sparkline } from '../ui/Charts';
import { Icon } from '../ui/Icon';
import { Badge, Banner, Card, Chip, Empty, PageHeader, StatusBadge, Value } from '../ui/Kit';
import { summaryFromOverview } from './overview';

type Filter = 'all' | 'attention' | 'notToday';
type SortKey = 'attention' | 'name' | 'latest';
export interface PatientListState {
  q: string;
  filter: Filter;
  sort: { key: SortKey; dir: 1 | -1 };
  focusedId: string | null;
  scroll: number;
}

/** FR-12 / US-12: linked patients with latest reading, 7-day average and flags; patients who need attention first. */
export function DashboardPage() {
  const { i18n, patients, readingsOf, overview } = useApp();
  const { t } = i18n;
  const nav = useNavigate();
  // Keep patient searches in the signed-in shell, out of URLs and persistent storage.
  const saved = useOutletContext<RefObject<PatientListState | null>>();
  const [q, setQ] = useState(saved.current?.q ?? '');
  const [filter, setFilter] = useState<Filter>(saved.current?.filter ?? 'all');
  const [sort, setSort] = useState<PatientListState['sort']>(saved.current?.sort ?? { key: 'attention', dir: -1 });
  const remember = (id: string) => {
    saved.current = { q, filter, sort, scroll: window.scrollY, focusedId: `patient-${id}` };
  };
  const missing = <span className="muted" aria-label={t('noData')}>–</span>;

  const rows = useMemo(
    () =>
      patients.map((p) => {
        const rs = readingsOf(p.id);
        const two = inRange(rs, lastNDays(14)).slice().reverse();
        const trend = two.map((r) => r.systolic).filter((v): v is number => v != null);
        // Signed in to the API: the server's numbers. Otherwise worked out from the demo readings.
        const o = overview?.find((x) => x.person.id === p.id);
        if (o) return { p, s: summaryFromOverview(o), today: o.recordedToday, trend };
        return { p, s: summarize(rs), today: rs.some((r) => isSameDay(r.takenAt, new Date())), trend };
      }),
    [patients, readingsOf, overview],
  );

  const counts = {
    all: rows.length,
    attention: rows.filter((r) => r.s.attentionScore > 0).length,
    notToday: rows.filter((r) => !r.today).length,
  };
  const out7 = rows.reduce((a, r) => a + r.s.outOfRange7, 0);
  const missed7 = rows.reduce((a, r) => a + r.s.missed7, 0);

  const query = fromKhmerDigits(q).trim().toLowerCase();
  const visible = rows
    .filter((r) => (filter === 'attention' ? r.s.attentionScore > 0 : filter === 'notToday' ? !r.today : true))
    .filter((r) => !query || [r.p.nameEn, r.p.nameKm, r.p.phone.replace(/\s/g, '')].some((s) => s.toLowerCase().includes(query.replace(/\s/g, '')) || s.toLowerCase().includes(query)))
    .sort((a, b) => {
      const d = sort.dir;
      if (sort.key === 'name') return d * i18n.name(a.p).localeCompare(i18n.name(b.p));
      if (sort.key === 'latest') return d * (a.s.latest?.takenAt ?? '').localeCompare(b.s.latest?.takenAt ?? '');
      return d * (a.s.attentionScore - b.s.attentionScore) || i18n.name(a.p).localeCompare(i18n.name(b.p));
    });

  const sortHeader = (key: SortKey, label: string) => {
    const active = sort.key === key;
    return (
      <th scope="col" aria-sort={active ? (sort.dir === 1 ? 'ascending' : 'descending') : 'none'}>
        <button type="button" className="sort-btn" onClick={() => setSort({ key, dir: active ? ((-sort.dir) as 1 | -1) : key === 'name' ? 1 : -1 })} title={t('sortBy', { col: label })}>
          {label}
          <Icon name={active ? (sort.dir === 1 ? 'sortUp' : 'sortDown') : 'sort'} size={16} />
        </button>
      </th>
    );
  };

  return (
    <>
      <PageHeader title={t('dashTitle')} subtitle={t('dashSubtitle', { date: i18n.date(new Date()) })}
        actions={
          <div className="search">
            <Icon name="search" />
            <input className="input" type="search" placeholder={t('searchPatients')} aria-label={t('searchPatients')} value={q} onChange={(e) => setQ(e.target.value)} />
          </div>
        }
      />
      <Card className="card-tight queue">
        <div className="toolbar">
          <div className="row-wrap" role="group" aria-label={t('colFlags')}>
            <Chip pressed={filter === 'all'} onClick={() => setFilter('all')} count={i18n.num(counts.all)}>
              {t('all')}
            </Chip>
            <Chip pressed={filter === 'attention'} onClick={() => setFilter('attention')} count={i18n.num(counts.attention)} icon="alert">
              {t('filterAttention')}
            </Chip>
            <Chip pressed={filter === 'notToday'} onClick={() => setFilter('notToday')} count={i18n.num(counts.notToday)} icon="clockAlert">
              {t('filterNotToday')}
            </Chip>
          </div>
        </div>
        {!rows.length ? (
          <Empty icon="patients" title={t('noPatients')} />
        ) : !visible.length ? (
          <Empty icon="search" title={t('noMatch')}>
            <button
              type="button"
              className="btn btn-secondary btn-sm"
              onClick={() => {
                setQ('');
                setFilter('all');
              }}
            >
              {t('clearFilters')}
            </button>
          </Empty>
        ) : (
          <div className="table-wrap">
            <table className="table responsive">
              <caption className="sr-only">{t('dashTitle')}</caption>
              <thead>
                <tr>
                  {sortHeader('name', t('colPatient'))}
                  {sortHeader('latest', t('colLatest'))}
                  {([['bp', 'mmHg'], ['m_glucose', 'mg/dL']] as const).map(([key, unit]) => (
                    <th key={key} scope="col" className="num">
                      {t(key)} <span className="cell-sub">({unit})</span>
                      <div className="cell-sub">{t('colAvg7')}</div>
                    </th>
                  ))}
                  <th scope="col" className="hide-sm trend">{t('colTrend')}</th>
                  {sortHeader('attention', t('colFlags'))}
                  <th scope="col">
                    <span className="sr-only">{t('actions')}</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {visible.map(({ p, s, trend }) => (
                  <tr key={p.id} className="clickable" onClick={() => { remember(p.id); nav(`/patients/${p.id}`); }}>
                    <td data-label={t('colPatient')}>
                      <Link className="row-link" id={`patient-${p.id}`} to={`/patients/${p.id}`} onClick={(e) => { e.stopPropagation(); remember(p.id); }}>
                        {i18n.name(p)}
                      </Link>
                      <div className="cell-sub">
                        {t('years', { n: p.age ?? 0 })} · {i18n.lang === 'km' ? p.conditionsKm : p.conditionsEn}
                      </div>
                    </td>
                    <td data-label={t('colLatest')}>
                      {s.latest ? (
                        <>
                          <div>{i18n.dateRelative(s.latest.takenAt)}</div>
                          <div className="cell-sub">{i18n.time(s.latest.takenAt)}</div>
                        </>
                      ) : t('noData')}
                    </td>
                    <td data-label={`${t('bp')} (mmHg)`} className="num">
                      {s.latest?.systolic != null ? <><Value k="systolic" v={s.latest.systolic} />/<Value k="diastolic" v={s.latest.diastolic} /></> : missing}
                      <div className="cell-sub"><span className="avg-label">{t('colAvg7')} </span>{s.avg7.systolic == null ? missing : `${i18n.num(s.avg7.systolic)}/${i18n.num(s.avg7.diastolic)}`}</div>
                    </td>
                    <td data-label={`${t('m_glucose')} (mg/dL)`} className="num">
                      {s.latest?.glucose == null ? missing : <Value k="glucose" v={s.latest.glucose} />}
                      <div className="cell-sub"><span className="avg-label">{t('colAvg7')} </span>{s.avg7.glucose == null ? missing : i18n.num(s.avg7.glucose)}</div>
                    </td>
                    <td data-label={t('colTrend')} className="hide-sm trend">
                      <Sparkline values={trend} label={`${t('colTrend')}: ${trend.map((v) => i18n.num(v)).join(', ')}`} />
                    </td>
                    <td data-label={t('colFlags')}>
                      {s.latestLevel && s.latestLevel !== 'normal' ? (
                        <StatusBadge level={s.latestLevel} />
                      ) : s.attentionScore > 0 ? (
                        <Badge kind="low" icon="clockAlert">{t('filterAttention')}</Badge>
                      ) : s.latest ? (
                        <StatusBadge level="normal" />
                      ) : null}
                      <div className="cell-sub">
                        {[
                          s.outOfRange7 > 0 && t('outOfRangeN', { n: s.outOfRange7 }),
                          s.missed7 > 0 && t('missedDays', { n: s.missed7 }),
                        ].filter(Boolean).join(' · ')}
                      </div>
                    </td>
                    <td className="hide-sm" style={{ width: 40 }}>
                      <Icon name="chevronRight" />
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
        <div className="pager small muted">
          <span>{t('kpiRecordedToday')} · {t('kpiOf', { n: rows.length - counts.notToday, total: rows.length })}</span>
          <span>{t('kpiOutOfRange7')} · {i18n.num(out7)}</span>
          <span>{t('kpiMissed7')} · {i18n.num(missed7)}</span>
        </div>
      </Card>
      <Banner icon="info">{t('attentionHint')}</Banner>
    </>
  );
}
