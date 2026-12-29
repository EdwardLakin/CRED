import { z } from 'zod'

const id = z.uuid().transform(s => s.toLowerCase())
const name = z.string().max(250).refine(s => !!s.trim())
const section = z.strictObject({id, name, items:z.string().max(4000)})
const unique = (values:string[]) => new Set(values).size === values.length
const key = (value:string) => value.trim().toLowerCase()
const template = z.strictObject({
  id, name, requirePhotos:z.boolean(), sections:z.array(section).min(1).max(100)
}).refine(t => {
  const titles = t.sections.flatMap(s => {
    const prompts = s.items.split(',').map(key).filter(Boolean)
    return prompts.length ? prompts.map(p => key(s.name)+' '+p) : [key(s.name)]
  })
  return unique(t.sections.map(s=>s.id)) && unique(t.sections.map(s=>key(s.name))) &&
    unique(titles) && titles.length <= 500 && titles.every(t=>t.length<=250)
})

const design = z.strictObject({
  theme:z.enum(['Classic','Modern','Minimal']), accent:z.string().regex(/^#[0-9a-fA-F]{6}$/),
  layout:z.enum(['Grid','Featured','Stacked']), columns:z.number().int().min(1).max(3),
  fullWidth:z.boolean(), timestamps:z.boolean(), markup:z.boolean(),
  header:z.string().max(60), footer:z.string().max(60), pageNumbers:z.boolean(),
  signatureLeft:z.boolean()
})
export type ReportDesign = z.infer<typeof design>
export const preferences = z.strictObject({
  business:z.strictObject({name:z.string().max(200),logo:z.base64().max(1600000).optional()}),
  designs:z.record(z.union([z.enum(['default','general','forklift']),z.uuid()]),design)
    .refine(d=>Object.keys(d).length<=103).optional(),
  inspector:z.string().max(200), voice:z.boolean(), wake:z.enum(['CRED','Inspector']),
  appearance:z.enum(['System','Light','Dark']),
  templates:z.array(template).max(100).refine(ts => unique(ts.map(t=>t.id)) &&
    unique(['general','forklift',...ts.map(t=>key(t.name))]))
})
export type Setup = z.infer<typeof preferences>
export type Snapshot = { revision:string; value:Setup; followsBrand:boolean; followsInspector:boolean }
const scope = {userID:id,organizationID:id}
export const requestSchema = z.union([
  z.strictObject(scope),
  z.strictObject({...scope,revision:z.string().length(64),value:preferences,
    resetBrand:z.boolean().optional(),resetInspector:z.boolean().optional()})
])
