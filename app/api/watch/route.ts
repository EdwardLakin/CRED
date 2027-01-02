import { z } from 'zod'
import { createAdminClient } from '@/lib/supabase/admin'
import { currentRevision, latest } from '@/features/ios/signed'

const headers = {
  'Cache-Control': 'private, no-store',
  'Referrer-Policy': 'no-referrer',
  'X-Robots-Tag': 'noindex, nofollow',
  'X-Content-Type-Options': 'nosniff',
}

// The PDF carries an independent random key for each clip in a fragment.
// Keep it out of HTTP request URLs, referrers and redirect logs.
export function GET() {
  return new Response(`<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>CRED inspection video</title>
<style>body{margin:0;background:#09172a;color:white;font:17px system-ui;display:grid;place-items:center;min-height:100dvh}
main{width:min(94vw,900px)}h1{font-size:1.25rem}video{width:100%;max-height:78dvh}p{color:#e5edf9}</style>
<main><h1>CRED · Inspection video</h1><p role="status">Loading video…</p>
<video controls playsinline hidden></video></main>
<script>
const [id,key]=location.hash.slice(1).split('/');
const player=document.querySelector('video'), message=document.querySelector('p');
function unavailable(){message.hidden=false;message.textContent='Video unavailable. Ask the inspector to check that the signed report has synced and is still active.'}
player.onerror=()=>{message.hidden=false;message.textContent='This video could not play. Reopen the link in your browser or try another device.'};
if(!id || !key) message.textContent='This link is incomplete. Open the original PDF and scan the video QR code.';
else
fetch('/api/watch',{method:'POST',credentials:'omit',headers:{'Content-Type':'application/json'},body:JSON.stringify({id,key})})
.then(r=>{if(!r.ok)throw Error();return r.json()})
.then(data=>{player.src=data.url;player.hidden=false;message.hidden=true}).catch(unavailable)
</script></html>`, {headers:{...headers,'Content-Type':'text/html; charset=utf-8',
    'Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; connect-src 'self'; media-src https:; frame-ancestors 'none'; base-uri 'none'"}})
}

export async function POST(request: Request) {
  const unavailable = () => new Response(null,{status:404,headers})
  try {
    const input = z.object({id:z.uuid(),key:z.uuid()}).safeParse(await request.json())
    if (!input.success) return unavailable()
    const db = createAdminClient()
    const {data:row} = await db.from('capture_items')
      .select('id,organization_id,documentation_session_id,storage_path,source_metadata,content_hash_sha256,evidence_review_status')
      .eq('id',input.data.id).eq('mime_type','video/mp4').eq('include_in_report',true).is('deleted_at',null).maybeSingle()
    if (!row || row.evidence_review_status==='excluded') return unavailable()
    const metadata = z.object({playbackKey:z.uuid()}).safeParse(row.source_metadata)
    if (!metadata.success || metadata.data.playbackKey!==input.data.key) return unavailable()
    const org=row.organization_id, sid=row.documentation_session_id
    const expected='organizations/'+org+'/sessions/'+sid+'/captures/ios-'+row.id+'-'+row.content_hash_sha256+'.mp4'
    if (!row.content_hash_sha256 || row.storage_path!==expected) return unavailable()
    const signed=await latest(org,sid)
    if (!signed || signed.revision!==await currentRevision(db,org,sid)) return unavailable()
    const link=await db.storage.from('documentation-captures').createSignedUrl(expected,300)
    if (!link.data?.signedUrl) return unavailable()
    return Response.json({url:link.data.signedUrl},{headers})
  } catch { return unavailable() }
}
