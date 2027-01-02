import { z } from 'zod'
import { createClient } from '@/lib/supabase/server'

const role = z.enum(['owner', 'admin', 'inspector', 'reviewer'])
const team = z.object({ id: z.uuid(), name: z.string(), role })
const index = z.object({ teams: z.array(team), invites: z.array(team.extend({ team: z.uuid() })) })
const brand = z.object({
  name: z.string(),
  accent: z.string().regex(/^#[0-9a-fA-F]{6}$/),
  footer: z.string(),
})
const workspace = z.object({
  role,
  brand,
  templates: z.array(z.object({ id: z.uuid(), name: z.string(), items: z.array(z.string()) })),
  members: z.array(z.object({ user: z.uuid(), role, email: z.string().nullable() })),
  invites: z.array(z.object({ id: z.uuid(), email: z.string(), role })),
  sites: z.array(z.object({ name: z.string(), id: z.uuid() })),
  repairs: z.array(
    z.object({
      id: z.uuid(),
      title: z.string(),
      location: z.string(),
      assignee: z.uuid(),
      due: z.string(),
      issue: z.string(),
      resolution: z.string().nullable(),
      state: z.enum(['open', 'completed', 'verified']),
    }),
  ),
  jobs: z.array(
    z.object({
      id: z.uuid(),
      location: z.string(),
      title: z.string(),
      assignee: z.uuid(),
      template_name: z.string().nullable(),
      items: z.array(z.string()),
      answers: z.array(z.enum(['pass', 'issue', 'na'])),
      brand: brand.nullable(),
      notes: z.string().nullable(),
      state: z.enum(['assigned', 'submitted', 'approved']),
    }),
  ),
})

export async function listBusinesses() {
  const db = await createClient()
  const result = index.safeParse((await db.rpc('business_index', {})).data)
  return result.success ? result.data : null
}
export async function loadBusiness(id: string) {
  const db = await createClient()
  const result = workspace.safeParse((await db.rpc('business_workspace', { p_team: id })).data)
  return result.success ? result.data : null
}
