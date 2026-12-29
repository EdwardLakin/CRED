import { readFile, writeFile } from "node:fs/promises";
import sharp from "sharp";

// CRED by ProFixIQ app icon. Platforms supply their own corner masks.
const source = await readFile("public/icons/cred-icon.svg", "utf8");
const square = source.replace('rx="74"', 'rx="0"');
const maskable = square.replace('<path ', '<path transform="translate(34 34) scale(.8)" ');
const wordmark = await readFile("public/icons/cred-wordmark.svg", "utf8");
const inverse = wordmark.replace("#071331", "#ffffff").replace("#002aff", "#5785ff");
await writeFile("public/icons/cred-wordmark-dark.svg", inverse);
await writeFile("public/icons/cred-maskable.svg", maskable);
await writeFile("public/splash/cred-splash.svg", `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1290 2796">
  <rect width="1290" height="2796" fill="#f1f5fc"/>
  ${wordmark.replace('<svg ', '<svg x="257" y="1278" width="776" height="240" ')}
</svg>\n`);
const raster = (svg, width) => sharp(Buffer.from(svg), {density: 300}).resize(width,width).ensureAlpha().png().toBuffer();
const apple = await raster(square, 180);
await writeFile("public/apple-touch-icon.png", apple);
await writeFile("public/apple-touch-icon-precomposed.png", apple);
for (const size of [192,512]) await writeFile(`public/icons/icon-${size}.png`, await raster(source, size));
await writeFile("public/icons/maskable-512.png", await raster(maskable, 512));
const icons = await Promise.all([16,32,48,64].map(size=>raster(source,size)));
const header = Buffer.alloc(6+16*icons.length);
header.writeUInt16LE(1,2);
header.writeUInt16LE(icons.length,4);
let offset = header.length;
icons.forEach((png,i)=>{
  const pos = 6+16*i;
  header[pos] = header[pos+1] = png.readUInt32BE(16);
  header.writeUInt16LE(1,pos+4);
  header.writeUInt16LE(32,pos+6);
  header.writeUInt32LE(png.length,pos+8);
  header.writeUInt32LE(offset,pos+12);
  offset += png.length;
});
await writeFile("app/favicon.ico", Buffer.concat([header,...icons]));
