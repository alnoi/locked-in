import { cp, mkdir, rm, readFile, writeFile } from 'node:fs/promises';
const output = new URL('./dist/', import.meta.url);
await rm(output, { recursive: true, force: true });
await mkdir(output);
for (const file of ['index.html','styles.css','app.js','copy.mjs','assets']) {
  await cp(new URL('./'+file, import.meta.url), new URL(file,output), { recursive:true });
}
if (process.env.TRACKIT_SKIP_DOWNLOADS !== '1') try {
  await cp(new URL('./downloads/', import.meta.url), new URL('downloads/', output), { recursive: true });
} catch (error) { if (error.code !== 'ENOENT') throw error; }
const commit = process.env.TRACKIT_SITE_COMMIT;
if (commit) {
  if (!/^[0-9a-f]{40}$/.test(commit)) throw new Error('Invalid landing commit');
  await writeFile(new URL('site-release.json', output), JSON.stringify({ commit }) + '\n');
  const version = commit.slice(0, 12);
  const html = await readFile(new URL('index.html', output), 'utf8');
  await writeFile(new URL('index.html', output), html.replace('href="/styles.css"', `href="/styles.css?v=${version}"`).replace('src="/app.js"', `src="/app.js?v=${version}"`));
  const app = await readFile(new URL('app.js', output), 'utf8');
  await writeFile(new URL('app.js', output), app.replace("'./copy.mjs'", "'./copy.mjs?v=" + version + "'"));
}
console.log('Built landing/dist. Run npm start for IP-based language selection.');
