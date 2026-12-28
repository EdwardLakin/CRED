"use client";
import {useRef, useState, type PointerEvent} from "react";
import Image from "next/image";
import {savePhotoMarkup} from "../markup";
import type {Stroke} from "../ink";
import styles from "./CaptureComposer.module.css";

export function PhotoMarkup({id, session, marked = false, label = "Markup"}: {
  id?: string; session: string; marked?: boolean; label?: string;
}) {
  const dialog = useRef<HTMLDialogElement>(null);
  const active = useRef<number | null>(null);
  const [color, setColor] = useState<Stroke["color"]>("red");
  const [lines, setLines] = useState<Stroke[]>([]);
  const [version, setVersion] = useState("");
  const [saved, setSaved] = useState(marked);
  const [busy, setBusy] = useState(false);
  const [ready, setReady] = useState(false);
  const [error, setError] = useState("");
  const url = `/api/dashboard/sessions/${session}/evidence/${id}/media?v=${version}`;
  function draw(e: PointerEvent<SVGSVGElement>, start: boolean) {
    if (!ready || busy || !e.isPrimary) return;
    if (start) {
      active.current = e.pointerId;
      e.currentTarget.setPointerCapture(e.pointerId);
    }
    if (active.current !== e.pointerId) return;
    const box = e.currentTarget.getBoundingClientRect();
    const clamp = (n: number) => Math.max(0, Math.min(n, 1));
    const point: [number,number] = [clamp((e.clientX-box.left)/box.width),clamp((e.clientY-box.top)/box.height)];
    setLines(old => {
      if (start) return [...old, {color, points:[point,point]}];
      const last = old.at(-1);
      return last ? [...old.slice(0,-1), {...last, points:[...last.points,point]}] : old;
    });
  }
  async function save(restore = false) {
    if (!id || busy || (restore && !window.confirm("Restore the original photo and remove all markup?"))) return;
    setBusy(true);
    try {
      const result = await savePhotoMarkup(session,id,restore ? [] : lines);
      const revision = String(Date.now());
      setVersion(revision);
      setSaved(result.marked);
      window.dispatchEvent(new CustomEvent("cred-photo-updated", {detail: {id, revision, marked: result.marked}}));
      dialog.current?.close();
    } catch { setError("Could not save markup. Check your connection and try again."); }
    finally { setBusy(false); }
  }
  return <>
    <button type="button" className={styles.textButton} disabled={!id} onClick={() => {
      setLines([]); setError(""); setVersion(String(Date.now())); setReady(false); dialog.current?.showModal();
    }}>{id ? label : "Markup after upload"}</button>
    <dialog ref={dialog} aria-label="Mark up photo" className={styles.inkDialog}
      onCancel={e => {if (busy) e.preventDefault();}}>
      <div className={styles.inkTools}>
        <button type="button" disabled={busy} onClick={() => dialog.current?.close()}>Cancel</button>
        <strong>Markup</strong>
        <button type="button" disabled={busy || !lines.length} onClick={() => save()}>{busy ? "Saving…" : "Done"}</button>
      </div>
      {version && <div className={styles.inkPhoto}>
        <Image src={url} alt="Photo for markup" unoptimized width={1600} height={1600}
          onLoad={() => setReady(true)} onError={() => setError("Cannot open this image.")}/>
        <svg onPointerDown={e=>draw(e,true)} onPointerMove={e=>draw(e,false)}
          onLostPointerCapture={()=>{active.current=null;}} viewBox="0 0 1000 1000" preserveAspectRatio="none">
          {lines.map((line,i)=><polyline key={i} fill="none" stroke={line.color==="red"?"#ef2837":"#ffdf00"}
            strokeWidth={9} strokeLinecap="round" strokeLinejoin="round"
            points={line.points.map(([x,y])=>x*1000+","+y*1000).join(" ")}/>)}
        </svg>
      </div>}
      <div className={styles.inkTools}>
        {(["red","yellow"] as const).map(c=><button key={c} type="button" aria-pressed={color===c}
          onClick={()=>setColor(c)}>{c==="red"?"Red":"Yellow"}</button>)}
        <button type="button" disabled={!lines.length || busy} onClick={()=>setLines(lines.slice(0,-1))}>Undo</button>
        {saved && <button type="button" disabled={busy} onClick={()=>save(true)}>Restore original</button>}
      </div>
      {error && <p role="alert">{error}</p>}
    </dialog>
  </>;
}
