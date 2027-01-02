'use client'

import { useActionState } from 'react'
import { inquire } from './actions'

export function InquiryForm() {
  const [state, action, pending] = useActionState(inquire, { status: 'idle' })
  if (state.status === 'sent') {
    return <p role="status"><strong>Thanks for your interest. Your request has been sent.</strong></p>
  }
  return (
    <form action={action}>
      <label>Your name<input name="name" autoComplete="name" required maxLength={100} defaultValue={state.values?.name} /></label>
      <label>Work email<input type="email" name="email" autoComplete="email" required maxLength={254} defaultValue={state.values?.email} /></label>
      <label>Company<input name="company" autoComplete="organization" required maxLength={150} defaultValue={state.values?.company} /></label>
      <label hidden>Leave blank<input name="website" autoComplete="off" tabIndex={-1} /></label>
      <label>What would you like to improve? (optional)
        <textarea name="message" rows={4} maxLength={1500} defaultValue={state.values?.message}
          placeholder="We want to track warranty repairs across several communities." />
      </label>
      <small>Please leave out customer names, addresses and private report links.</small>
      {state.error && <strong role="alert">{state.error}</strong>}
      <button disabled={pending}>{pending ? 'Sending…' : 'Request early access'}</button>
    </form>
  )
}
