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
    ['@fontsource/noto-serif/400.css', 'noto-serif/400.css'],
    ['@fontsource/noto-serif/500.css', 'noto-serif/500.css'],
    ['@fontsource/noto-serif/400-italic.css', 'noto-serif/400-italic.css'],
    ['@fontsource/noto-serif/600.css', 'noto-serif/600.css'],
    ['@fontsource/noto-serif/files', 'noto-serif/files', (f) => !/\.woff2?$/.test(f) || /-(400-normal|500-normal|600-normal|400-italic)\.woff2?$/.test(f)],
    // /mng/ (Mongolian dictionary)
    ['@fontsource/eb-garamond/400.css', 'eb-garamond/400.css'],
    ['@fontsource/eb-garamond/500.css', 'eb-garamond/500.css'],
    ['@fontsource/eb-garamond/600.css', 'eb-garamond/600.css'],
    ['@fontsource/eb-garamond/400-italic.css', 'eb-garamond/400-italic.css'],
    ['@fontsource/eb-garamond/files', 'eb-garamond/files', (f) => !/\.woff2?$/.test(f) || /-(400-normal|500-normal|600-normal|400-italic)\.woff2?$/.test(f)],
];

rmSync(out, { recursive: true, force: true });
for (const [from, to, filter] of copies) {
    mkdirSync(`${out}/${to}`.replace(/\/[^/]+\.[a-z]+$/, ''), { recursive: true });
    cpSync(`node_modules/${from}`, `${out}/${to}`, { recursive: true, filter: (f) => !f.endsWith(".map") && (filter ?? (() => true))(f) });
}
console.log(`vendor assets copied to ${out}/`);
