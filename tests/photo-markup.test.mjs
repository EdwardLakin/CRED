import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import test from "node:test";
import ts from "typescript";
import sharp from "sharp";
const source = readFileSync("src/features/capture/ink.ts", "utf8");
const js = ts.transpileModule(source,{compilerOptions:{target:ts.ScriptTarget.ES2022,module:ts.ModuleKind.ES2022}}).outputText;
const {overlay} = await import("data:text/javascript;base64,"+Buffer.from(js).toString("base64"));

test("markup remains centered on landscape and portrait photos", async ()=>{
  for (const [w,h] of [[600,300],[300,600]]) {
    const svg = overlay([{color:"red",points:[[0.1,0.5],[0.9,0.5]]}],w,h);
    const data = await sharp(Buffer.from(svg)).ensureAlpha().raw().toBuffer();
    const center = (w*h/2 + w/2)*4;
    assert.deepEqual([...data.subarray(center,center+4)],[239,40,55,255]);
    assert.equal(data[3],0);
  }
});

test("invalid coordinates never reach the markup renderer",()=>{
  for (const n of [-1,2,Infinity,NaN,"0.2",null]) {
    assert.throws(()=>overlay([{color:"red",points:[[n,0],[1,1]]}],640,480));
  }
});
