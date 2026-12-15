<?php
/**
 * mng_cache.php — cache parsed XML as PHP arrays in OPcache (rkts_code addition, not upstream)
 * ----------------------------------------------------------------------------------------------
 * index.php and tib.php parse root.xml (13 MB), Mv.xml, saran.xml, … on every request. mng_cached()
 * runs the loader once, writes the result as `<?php return [...];` under /tmp/mng-cache and
 * includes that file from then on: OPcache keeps the array in shared memory, so a request
 * neither parses XML nor copies the array.
 *
 * The cache file name contains the source file's mtime and size and the mtimes of the code
 * that shapes the data (the loader's file, the requesting script, this file), so a data sync
 * or a code change gets a new file (old ones are removed). Nothing is cached when the loader
 * returns an empty array (missing or broken XML), and every error falls back to calling the
 * loader directly: worst case is the old speed, never a broken page.
 * /tmp is the container's tmpfs, so each php container builds its own cache on first use.
 */

const MNG_CACHE_DIR = '/tmp/mng-cache';

function mng_cached(string $name, string $src, callable $load): array {
    $st = @stat($src);
    if ($st === false) return $load($src);
    $codeMtime = 0;
    foreach ([(new ReflectionFunction(Closure::fromCallable($load)))->getFileName(),
              $_SERVER['SCRIPT_FILENAME'] ?? '', __FILE__] as $f) {
        if ($f) $codeMtime = max($codeMtime, (int)@filemtime($f));
    }
    $key   = sprintf('%s-%x-%x-%x', $name, $st['mtime'], $st['size'], $codeMtime);
    $cache = MNG_CACHE_DIR . "/$key.php";

    if (is_file($cache)) {
        $data = include $cache;
        if (is_array($data)) return $data;
    }

    $data = $load($src);
    if ($data === []) return $data;

    // write to a temp file, then rename: concurrent requests see the old file or the full new one
    if (!is_dir(MNG_CACHE_DIR)) @mkdir(MNG_CACHE_DIR, 0700, true);
    $tmp = @tempnam(MNG_CACHE_DIR, ".$name-");
    if ($tmp === false) return $data;
    if (@file_put_contents($tmp, '<?php return ' . var_export($data, true) . ";\n") === false
        || !@rename($tmp, $cache)) {
        @unlink($tmp);
        return $data;
    }
    foreach (glob(MNG_CACHE_DIR . "/$name-*.php") ?: [] as $old) {
        if ($old !== $cache) @unlink($old);
    }
    return $data;
}

/**
 * index.php's headword list with the per-headword work of searchWords() done in advance:
 * loadRoots() unchanged, plus
 *   _cyr        mb_strtolower(cyrillic)
 *   _nt, _nt2   normalizeTranscript(transcript / transcript2)
 *   _ft, _ft2   normalizeFuzzy(transcript / transcript2)
 *   _v          per variant (same order as 'variants', which stays untouched):
 *               ['t' => type, 'v' => value, plus 'lc' => lowercased (cyrillic) or
 *                'n' => normalizeTranscript, 'f' => normalizeFuzzy (transcript types)]
 * searchWords() then only compares strings. Runs once per cache build (normalizeTranscript and
 * normalizeFuzzy live in index.php, whose mtime is part of the cache key).
 */
function mng_roots_for_search(string $rootXml): array {
    $roots = loadRoots($rootXml);
    foreach ($roots as &$it) {
        $it['_cyr'] = mb_strtolower($it['cyrillic'], 'UTF-8');
        $it['_nt']  = normalizeTranscript($it['transcript']);
        $it['_nt2'] = normalizeTranscript($it['transcript2']);
        $it['_ft']  = normalizeFuzzy($it['transcript']);
        $it['_ft2'] = normalizeFuzzy($it['transcript2']);
        $it['_v']   = [];
        foreach ($it['variants'] as $v) {
            $val = $v['value'];
            $it['_v'][] = match ($v['type']) {
                'cyrillic' => ['t' => 'cyrillic', 'v' => $val, 'lc' => mb_strtolower($val, 'UTF-8')],
                'unicode'  => ['t' => 'unicode',  'v' => $val],
                default    => ['t' => $v['type'], 'v' => $val,
                               'n' => normalizeTranscript($val), 'f' => normalizeFuzzy($val)],
            };
        }
    }
    unset($it);
    return $roots;
}
