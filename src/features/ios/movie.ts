// CRED exports non-fragmented MP4. Inspect container metadata before accepting
// evidence. AVFoundation also decodes a frame before local save and on restore.
function boxes(data: Buffer, start: number, end: number) {
  const found: {type:string; start:number; end:number}[] = []
  while (start < end) {
    if (found.length >= 1024 || end - start < 8) throw Error('Invalid box')
    const size = data.readUInt32BE(start)
    if (size < 8 || size > end - start) throw Error('Invalid size')
    found.push({type:data.toString('latin1', start+4, start+8), start:start+8, end:start+size})
    start += size
  }
  return found
}

export function validMovie(data:Buffer) {
  try {
    const top = boxes(data, 0, data.length)
    const movies = top.filter(b=>b.type==='moov')
    if (top[0]?.type!=='ftyp' || movies.length!==1 || top.some(b=>b.type==='moof') ||
        !top.some(b=>b.type==='mdat' && b.end>b.start)) return false
    const children = boxes(data,movies[0].start,movies[0].end)
    const header = children.find(b=>b.type==='mvhd')
    if (!header || data[header.start]>1) return false
    const long = data[header.start]===1
    const scaleOffset = header.start+(long ? 20 : 12)
    if (scaleOffset+(long ? 12 : 8)>header.end) return false
    const scale = data.readUInt32BE(scaleOffset)
    const duration = long ? Number(data.readBigUInt64BE(scaleOffset+4)) : data.readUInt32BE(scaleOffset+4)
    if (!duration || !scale || duration>60*scale) return false
    return children.filter(b=>b.type==='trak').some(track=>{
      const media = boxes(data,track.start,track.end).find(b=>b.type==='mdia')
      return !!media && boxes(data,media.start,media.end).some(b=>
        b.type==='hdlr' && b.end-b.start>=12 && data.toString('latin1',b.start+8,b.start+12)==='vide')
    })
  } catch { return false }
}
