import { mkdir, readFile, writeFile } from "node:fs/promises";
import sharp from "sharp";

const assets = new URL("../App/Assets.xcassets/", import.meta.url);
const set = new URL("AppIcon.appiconset/", assets);
const input = await readFile(new URL("../../public/icons/cred-icon.svg", import.meta.url), "utf8");
await mkdir(set, { recursive: true });
const info = { author: "xcode", version: 1 };
await writeFile(new URL("Contents.json", assets), JSON.stringify({ info }));
await writeFile(new URL("Contents.json", set), JSON.stringify({ info, images: [
  { filename: "CRED.png", idiom: "universal", platform: "ios", size: "1024x1024" }
]}));
const image = await sharp(Buffer.from(input.replace('rx="112"', 'rx="0"')), {density: 144})
  .resize(1024, 1024).flatten({background: "#14213d"}).png().toBuffer();
await writeFile(new URL("CRED.png", set), image);
