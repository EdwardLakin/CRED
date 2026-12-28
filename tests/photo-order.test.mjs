import assert from "node:assert/strict";
import test from "node:test";
import ts from "typescript";
import {readFileSync} from "node:fs";
const js = ts.transpileModule(readFileSync("src/features/capture/photo-order.ts","utf8"), {
  compilerOptions: {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.ES2022}
}).outputText;
const {orderPhotos} = await import("data:text/javascript;base64," + Buffer.from(js).toString("base64"));
const batch = orderPhotos([{id:1},{id:2},{id:3}],"Oil leak",0);
test("remove first and reorder retain one primary and one description", () => {
  const rest = orderPhotos(batch.slice(1).reverse(),"Oil leak",0);
  assert.deepEqual(rest.map(f => [f.id,f.attachmentOrder,f.attachmentKind,f.note]),
    [[3,1,"primary","Oil leak"],[2,2,"supporting",""]]);
});
test("appended photos cannot claim the existing primary note", () => {
  const added = orderPhotos(batch,"Do not copy",5);
  assert.deepEqual(added.map(f=>f.attachmentOrder),[6,7,8]);
  assert.ok(added.every(f=>f.attachmentKind==="supporting" && f.note===""));
});
