// Copies every dependency in package.json to dist/<package>/ (→ /www/vendor/<package>/ in the nginx
// image), in the package's own layout. A CDN path maps directly:
//   https://cdn.jsdelivr.net/npm/<package>@<version>/<path>  →  ../vendor/<package>/<path>
// Nothing to add here for a new package: npm install --package-lock-only --save-exact <package>@<version>.
// Left out: source maps, Markdown and HTML (docs and demo pages are not served from our origin).
import { cpSync, readFileSync, rmSync } from 'node:fs';

const out = 'dist';
const skip = /\.(map|md|markdown|html?)$/i;
const deps = Object.keys(JSON.parse(readFileSync('package.json', 'utf8')).dependencies ?? {});

rmSync(out, { recursive: true, force: true });
for (const name of deps) {
    const root = `node_modules/${name}`;
    // nested node_modules (the package's own dependencies) are not browser files
    cpSync(root, `${out}/${name}`, {
        recursive: true,
        filter: (f) => !skip.test(f) && !f.slice(root.length).includes('/node_modules'),
    });
}
console.log(`${deps.length} packages copied to ${out}/`);
