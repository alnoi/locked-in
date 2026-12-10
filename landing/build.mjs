import { cp, mkdir, rm } from 'node:fs/promises';
const output = new URL('./dist/', import.meta.url);
await rm(output, { recursive: true, force: true });
await mkdir(output);
for (const file of ['index.html','styles.css','app.js','copy.mjs','assets']) {
  await cp(new URL('./'+file, import.meta.url), new URL(file,output), { recursive:true });
}
try {
  await cp(new URL('./downloads/', import.meta.url), new URL('downloads/', output), { recursive: true });
} catch (error) { if (error.code !== 'ENOENT') throw error; }
console.log('Built landing/dist. Run npm start for IP-based language selection.');
