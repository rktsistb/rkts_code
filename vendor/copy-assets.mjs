// Copies the browser files of the pinned packages to dist/ (→ /www/vendor/ in the nginx image).
// Layout: vendor/<name>/... ; the pages reference these paths.
import { cpSync, mkdirSync, rmSync } from 'node:fs';

const out = 'dist';
const copies = [
    ['bootstrap/dist/css', 'bootstrap/css'],
    ['bootstrap/dist/js', 'bootstrap/js'],
    ['bootstrap-icons/font', 'bootstrap-icons'],
    ['leaflet/dist', 'leaflet'],
    ['leaflet.markercluster/dist', 'leaflet.markercluster'],
    ['leaflet.heat/dist', 'leaflet.heat'],
    ['openseadragon/build/openseadragon', 'openseadragon'],
    ['jszip/dist', 'jszip'],
    ['chart.js/dist', 'chart.js'],
    ['lunr/lunr.js', 'lunr/lunr.js'],
    ['lunr/lunr.min.js', 'lunr/lunr.min.js'],
];

// Web fonts (@fontsource, self-hosted instead of Google Fonts). Faces per family: the weights and
// styles the pages use. Each face's CSS uses unicode-range, so browsers only download the files
// for scripts a page actually contains. The CSS files keep their names: <weight>[-italic].css
const fonts = {
    'noto-sans':           ['400', '500', '600', '700', '800', '400-italic', '600-italic', '700-italic'], // rKTs body/headings (style.css)
    'noto-serif':          ['400', '500', '600', '400-italic', '600-italic'],         // bodong.html, /mng/
    'eb-garamond':         ['400', '500', '600', '400-italic', '500-italic', '600-italic'], // /mng/
    'noto-serif-tibetan':  ['400', '600', '700'],                                      // Tibetan (style.css, /mng/)
    'noto-sans-mongolian': ['400'],                                                    // Mongolian script fallback
    'jomolhari':           ['400'],                                                    // Tibetan in handlist.html
};
for (const [family, faces] of Object.entries(fonts)) {
    for (const face of faces) copies.push([`@fontsource/${family}/${face}.css`, `${family}/${face}.css`]);
    const wanted = new RegExp(`-(${faces.map((f) => (f.includes('-') ? f : `${f}-normal`)).join('|')})\\.woff2?$`);
    copies.push([`@fontsource/${family}/files`, `${family}/files`, (f) => !/\.woff2?$/.test(f) || wanted.test(f)]);
}

rmSync(out, { recursive: true, force: true });
for (const [from, to, filter] of copies) {
    mkdirSync(`${out}/${to}`.replace(/\/[^/]+\.[a-z]+$/, ''), { recursive: true });
    cpSync(`node_modules/${from}`, `${out}/${to}`, { recursive: true, filter: (f) => !f.endsWith(".map") && (filter ?? (() => true))(f) });
}
console.log(`vendor assets copied to ${out}/`);
