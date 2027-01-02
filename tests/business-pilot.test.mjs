import test from 'node:test'
import assert from 'node:assert/strict'
import { randomUUID } from 'node:crypto'
import { readFileSync } from 'node:fs'
import { PGlite } from '@electric-sql/pglite'

test('Business pilot isolates companies, invitations, assignments and approvals', async (t) => {
  const db = new PGlite()
  t.after(() => db.close())
  const [owner, other, worker, reviewer] = Array.from({ length: 4 }, () => randomUUID())
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth;
    create table auth.users(id uuid primary key,email text,email_confirmed_at timestamptz);
    create function auth.uid() returns uuid language sql stable as $$select current_setting('test.uid')::uuid$$;
    insert into auth.users values ('${owner}','owner@example.org',now()),('${other}','other@example.org',now()),
      ('${worker}','worker@example.org',null),('${reviewer}','reviewer@example.org',now());
  `)
  await db.exec(readFileSync('supabase/migrations/20270102054000_business_pilot.sql', 'utf8'))
  await db.exec(readFileSync('supabase/migrations/20270102160000_company_templates.sql', 'utf8'))
  const get = async (sql, ...args) =>
    (await db.query('select ' + sql + ' as result', args)).rows[0].result
  const as = (uid) => db.exec("reset role; set test.uid='" + uid + "'; set role authenticated")
  const create = (uid, name) => get('public.provision_business($1,$2)', uid, name)
  const team = await create(owner, 'West')
  const east = await create(other, 'East')
  const view = (id = team) => get('public.business_workspace($1)', id)
  const index = () => get('public.business_index()')
  const act = (op, body = {}, id = team) => get('public.business_action($1,$2,$3)', id, op, body)
  await db.exec('set role anon')
  await assert.rejects(index())
  await as(owner)
  await assert.rejects(create(owner, 'Another'))
  await assert.rejects(db.query('select * from cred_business.members'))
  await assert.rejects(view(east))
  await assert.rejects(act('invite', { email: 'other@example.org', role: 'owner' }))
  await act('invite', { email: 'Worker@example.org', role: 'inspector' })
  await act('invite', { email: 'reviewer@example.org', role: 'reviewer' })
  const invitation = (await view()).invites.find((i) => i.role === 'inspector').id
  await as(other)
  await assert.rejects(act('accept', { id: invitation }))
  await as(worker)
  await assert.rejects(act('accept', { id: invitation }))
  await db.exec(
    "reset role; update auth.users set email_confirmed_at=now() where id='" +
      worker +
      "'; set role authenticated",
  )
  await act('accept', { id: invitation })
  await assert.rejects(act('accept', { id: invitation }))
  await assert.rejects(act('invite', { email: 'other@example.org', role: 'admin' }))
  await as(reviewer)
  await act('accept', { id: (await index()).invites[0].id })
  await as(owner)
  await act('site', { name: 'Lot 42' })
  const site = (await view()).sites[0].id
  await assert.rejects(act('assign', { site, title: 'Leak', user: other }))
  await act('assign', { site, title: 'Walkthrough', user: worker })
  const id = (await view()).jobs[0].id
  await as(other)
  await assert.rejects(act('assign', { site, title: 'Leak', user: other }, east))
  await as(worker)
  assert.deepEqual((await view()).members, [])
  await act('submit', { id, notes: 'Cracked tile' })
  await assert.rejects(act('approve', { id }))
  await as(reviewer)
  await act('approve', { id })
  await as(owner)
  const repair = { id, user: worker, issue: 'Replace cracked tile', due: '2027-01-05' }
  await assert.rejects(act('repair', { ...repair, user: other }))
  await act('repair', repair)
  const fix = (await view()).repairs[0].id
  await assert.rejects(act('complete', { id: fix, resolution: 'Wrong user' }))
  await as(worker)
  await act('complete', { id: fix, resolution: 'Replaced tile' })
  await assert.rejects(act('verify', { id: fix }))
  await as(reviewer)
  await act('verify', { id: fix })
  await as(owner)
  assert.equal((await view()).repairs[0].state, 'verified')
  await assert.rejects(act('transfer', { id: fix, user: owner }))
  await act('assign', { site, title: 'Second inspection', user: owner })
  const second = (await view()).jobs.find((j) => j.assignee === owner).id
  await act('submit', { id: second, notes: 'Check trim' })
  await assert.rejects(act('approve', { id: second }))
  await assert.rejects(act('repair', { ...repair, id: second }))
  const setup = { name: 'Possession', items: 'Doors\r\nWindows\n  \nTile' }
  await act('template', setup)
  await assert.rejects(act('template', { ...setup, name: 'possession' }))
  await assert.rejects(act('template', { name: 'Empty', items: ' ' }))
  const template = (await view()).templates[0].id
  await act('brand', { name: 'West Homes', accent: '#1240aa', footer: 'Warranty team' })
  await assert.rejects(act('brand', { name: 'Bad', accent: 'red' }))
  const job = { template, site, title: 'Pre-delivery', user: worker }
  await act('assign', job)
  await as(other)
  await act('site', { name: 'Another lot' }, east)
  await assert.rejects(
    act('assign', { ...job, site: (await view(east)).sites[0].id, user: other }, east),
  )
  await as(worker)
  await assert.rejects(act('brand', { name: 'Change', accent: '#000000' }))
  await assert.rejects(act('archive_template', { id: template }))
  await assert.rejects(act('template', setup))
  await as(owner)
  await act('archive_template', { id: template })
  await assert.rejects(act('assign', job))
  await act('brand', { name: 'New West', accent: '#303030' })
  await as(worker)
  const assigned = (await view()).jobs.find((j) => j.template_name === 'Possession')
  assert.equal(assigned.brand.name, 'West Homes')
  assert.deepEqual(assigned.items, ['Doors', 'Windows', 'Tile'])
  const payload = { id: assigned.id, notes: 'Bathroom tile cracked' }
  await assert.rejects(act('submit', payload))
  await assert.rejects(act('submit', { ...payload, answers: ['pass', 'na', null] }))
  await assert.rejects(act('submit', { ...payload, answers: ['pass', 'na', 'invalid'] }))
  await act('submit', { ...payload, answers: ['pass', 'na', 'issue'] })
  await as(reviewer)
  assert.deepEqual((await view()).jobs.find((j) => j.id === assigned.id).answers, [
    'pass',
    'na',
    'issue',
  ])
  await act('approve', { id: assigned.id })
  await as(owner)
  await assert.rejects(act('remove', { user: owner }))
  await act('remove', { user: worker })
  assert.equal((await view()).jobs.find((j) => j.id === id).state, 'approved')
  await as(worker)
  await assert.rejects(view())
  assert.deepEqual((await index()).teams, [])
})
