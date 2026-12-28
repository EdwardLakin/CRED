import { requireSessionWorkspace } from '@/features/sessions/data'
import Editor from './Editor'

export default async function InspectionSettings() {
  const {profile}=await requireSessionWorkspace()
  return <Editor key={profile.id} userID={profile.user_id} organizationID={profile.organization_id}/>
}
