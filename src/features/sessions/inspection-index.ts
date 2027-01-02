import { signedArchive } from '@/features/ios/signed'
import type { requireSessionWorkspace } from './data'

export const tabs = [
  ['all', 'All'], ['active', 'In Progress'], ['completed', 'Completed'], ['archived', 'Archived'],
] as const
export type SessionFilter = typeof tabs[number][0]
export function normalizeFilter(value?: string): SessionFilter {
  return tabs.find(([key]) => key === value)?.[0] ?? 'all'
}

type Entry = {id:string, status:string, review_status:string | null, archived_at:string | null}

export function groupInspections(rows: Entry[], signed: ReadonlyMap<string,string>) {
  const groups: Record<SessionFilter,string[]> = {all:[], active:[], completed:[], archived:[]}
  for (const row of rows) {
    if (row.archived_at) {
      groups.archived.push(row.id)
      continue
    }
    groups.all.push(row.id)
    const done = signed.has(row.id) || row.status === 'finalized' || row.review_status === 'ready_for_delivery'
    groups[done ? 'completed' : 'active'].push(row.id)
  }
  return groups
}

// Bucket the compact index before paging, then hydrate only visible cards.
export async function inspectionIndex({supabase,profile}: Awaited<ReturnType<typeof requireSessionWorkspace>>,
  search: string, filter: SessionFilter, offset: number) {
  const rows: Entry[] = []
  for (let start = 0; ; start += 200) {
    let query = supabase.from('documentation_sessions')
      .select('id,status,review_status,archived_at')
      .eq('organization_id',profile.organization_id).is('deleted_at',null)
    if (search) {
      query = query.or(`title.ilike.%${search}%,display_id.ilike.%${search}%,customer_name.ilike.%${search}%,asset_label.ilike.%${search}%,unit_number.ilike.%${search}%,vin.ilike.%${search}%`)
    }
    const {data,error} = await query.order('created_at',{ascending:false}).order('id').range(start,start+199)
    if (error) throw new Error(error.message)
    rows.push(...data)
    if (data.length < 200) break
  }
  const signed = await signedArchive(supabase,profile,rows.filter(r=>!r.archived_at).map(r=>r.id))
  const groups = groupInspections(rows,signed)
  const ids = groups[filter].slice(offset,offset+40)
  const hasNext = groups[filter].length > offset+40
  const loadCards = async () => {
    if (!ids.length) return []
    const query = supabase.from('documentation_sessions')
      .select('*,documentation_items!documentation_items_session_scope_fkey(updated_at,deleted_at),capture_items!capture_items_documentation_session_id_fkey(updated_at,deleted_at)')
      .eq('organization_id',profile.organization_id).is('deleted_at',null).in('id',ids)
    const {data,error} = await (filter === 'archived' ? query.not('archived_at','is',null) : query.is('archived_at',null))
      .order('created_at',{ascending:false}).order('id')
    if (error) throw new Error(error.message)
    return data.map(({documentation_items,capture_items,...row}) => {
      const latest = [...documentation_items,...capture_items].reduce((stamp,item) =>
        Math.max(stamp,Date.parse(item.updated_at ?? '') || 0,Date.parse(item.deleted_at ?? '') || 0),
        Date.parse(row.updated_at ?? row.created_at ?? '') || 0)
      return {...row,updated_at:latest ? new Date(latest).toISOString() : row.updated_at}
    })
  }
  return {groups,signed,hasNext,sessions:await loadCards()}
}
