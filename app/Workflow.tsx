'use client'

import Image from 'next/image'
import { useRef, useState } from 'react'
import styles from './home.module.css'

const steps = [
  {
    name: 'Capture',
    title: 'Say what you see.',
    detail:
      'Describe the issue while you walk around the vehicle. Add a photo or a video to the same finding.',
    alt: 'Capture screen with the sample vehicle inspection',
  },
  {
    name: 'Review',
    title: 'Check the details.',
    detail:
      'Read through the findings, correct a note or add a missing photo. Everything stays with the item it belongs to.',
    alt: 'Review of the vehicle findings and supporting photos',
  },
  {
    name: 'Approve',
    title: 'Sign when it’s ready.',
    detail: 'Check the inspector details and add your signature. You decide when the report is ready to go.',
    alt: 'Inspector approval and signature screen',
  },
  {
    name: 'Export',
    title: 'Send it from the job.',
    detail:
      'Open the finished PDF and share it by text or email. Your customer can read the report without a CRED account.',
    alt: 'Export view of the approved vehicle inspection',
  },
]

export function Workflow() {
  const [active, select] = useState(0)
  const zoom = useRef<HTMLDialogElement>(null)
  const step = steps[active]
  const src = '/marketing/cred/' + step.name.toLowerCase() + '.webp'
  return (
    <section id="workflow" className={styles.tour}>
      <div className={styles.intro}>
        <strong className={styles.kicker}>The four-step workflow</strong>
        <h2>One inspection, start to finish.</h2>
        <p>Follow a vehicle walkthrough in the iPhone app. Select a step to see the screen.</p>
      </div>
      <div className={styles.choices} role="group" aria-label="Inspection steps">
        {steps.map((item, i) => (
          <button
            key={item.name}
            type="button"
            aria-pressed={i === active}
            aria-controls="step-screen"
            onClick={() => select(i)}
          >
            <span>0{i + 1}</span>
            {item.name}
          </button>
        ))}
        <div className={styles.description} aria-live="polite">
          <h3>{step.title}</h3>
          <p>{step.detail}</p>
        </div>
      </div>
      <div id="step-screen" className={styles.viewer}>
        <button
          type="button"
          aria-label={'Enlarge ' + step.name + ' screenshot'}
          onClick={() => zoom.current?.showModal()}
        >
          <Image key={src} unoptimized src={src} width={850} height={1848} alt={step.alt} />
          <span>View full screen ↗</span>
        </button>
      </div>
      <dialog
        ref={zoom}
        className={styles.zoom}
        aria-label={step.name + ' screenshot'}
        onClick={() => zoom.current?.close()}
      >
        <button type="button" aria-label="Close screenshot">
          ×
        </button>
        <Image unoptimized src={src} width={850} height={1848} alt={step.alt} />
      </dialog>
    </section>
  )
}
