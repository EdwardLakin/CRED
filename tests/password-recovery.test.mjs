import test from 'node:test'
import assert from 'node:assert/strict'
import ts from 'typescript'
import { readFileSync } from 'node:fs'
import { createRequire } from 'node:module'
const require = createRequire(import.meta.url)
const js = ts.transpileModule(readFileSync('app/forgot-password/actions.ts','utf8'), {
  compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.CommonJS}
}).outputText

function setup({allowed=true,unknown=false}={}) {
  const events=[]
  let work
  const admin={
    rpc: async (name,keys)=>{
      assert.equal(name,'cred_recovery_allowed')
      assert.ok(!JSON.stringify(keys).includes('example.org'))
      events.push('checked')
      return {data:allowed}
    },
    auth:{admin:{generateLink: async input=>{
      events.push(input)
      return unknown ? {error:{code:'user_not_found'}} : {data:{properties:{hashed_token:'sample-token'},user:{email:input.email}}}
    }}}
  }
  const modules={
    'next/headers':{headers:async()=>new Headers({'x-real-ip':'127.0.0.1','host':'foreign.invalid'})},
    'next/navigation':{redirect:url=>{throw Error(url)}},
    'next/server':{after:task=>{work=task}},
    '@/lib/supabase/admin':{createAdminClient:()=>admin}
  }
  const out={}
  new Function('require','exports','process','fetch',js)(name=>modules[name]??require(name),out,
    {env:{SENDGRID_API_KEY:'local',REPORT_EMAIL_FROM:'sender@example.org'}},
    async (url,options)=>{events.push([url,JSON.parse(options.body)]);return {ok:true}})
  return async email=>{
    const form = new FormData()
    form.set('email',email)
    await assert.rejects(out.requestReset(form), /forgot-password\?sent=1/)
    assert.deepEqual(events,[])
    await work()
    return events
  }
}

test('recovery uses a fixed CRED destination and a single untracked link',async()=>{
  const events=await setup()(' Test@Example.org ')
  assert.deepEqual(events[1],{type:'recovery',email:'test@example.org'})
  const [url,mail]=events[2]
  assert.equal(url,'https://api.sendgrid.com/v3/mail/send')
  assert.equal(mail.tracking_settings.click_tracking.enable,false)
  assert.equal(mail.personalizations[0].to[0].email,'test@example.org')
  for(const part of mail.content) assert.ok(part.value.includes('https://credinspections.com/reset-password#recovery=sample-token'))
})
test('unknown account returns the same response with no email',async()=>{
  assert.equal((await setup({unknown:true})('test@example.org')).length,2)
})
test('throttled requests never generate or send another token',async()=>{
  assert.deepEqual(await setup({allowed:false})('test@example.org'),['checked'])
})
