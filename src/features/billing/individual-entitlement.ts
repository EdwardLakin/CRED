export const FREE_REPORT_LIMIT = 3
export const FREE_REPORT_LIMIT_MESSAGE = 'You have completed your three free reports. Subscribe to CRED Pro to finalize another report. Your draft and evidence are still saved.'

// PostgreSQL raises this exact error from the atomic finalization gate.
export function isFreeReportLimitError(error: { code?: string; message?: string } | null | undefined) {
  return error?.code === 'P0001' && error.message === 'CRED_FREE_REPORT_LIMIT'
}

export function getReportLimitMessage(error: { code?: string; message: string }) {
  return isFreeReportLimitError(error) ? FREE_REPORT_LIMIT_MESSAGE : error.message
}

export function summarizeIndividualEntitlement(freeReportsUsed: number, proAccessUntil: string | null, now = new Date(), preview = false) {
  const remaining = Math.max(0, FREE_REPORT_LIMIT - freeReportsUsed)
  const pro = proAccessUntil !== null && Date.parse(proAccessUntil) > now.getTime()
  return {
    mode: 'individual' as const,
    plan: pro ? 'pro' as const : 'free' as const,
    freeReportsUsed,
    freeReportsRemaining: remaining,
    freeReportLimit: FREE_REPORT_LIMIT,
    proAccessUntil,
    preview,
    canFinalizeNewReport: preview || pro || remaining > 0,
  }
}
