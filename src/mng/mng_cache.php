<?php
/**
 * mng_cache.php — cache parsed XML as PHP arrays in OPcache (rkts_code addition, not upstream)
 * ----------------------------------------------------------------------------------------------
 * index.php and tib.php parse root.xml (13 MB), Mv.xml, saran.xml, … on every request. mng_cached()
 * runs the loader once, writes the result as `<?php return [...];` under /tmp/mng-cache and
 * includes that file from then on: OPcache keeps the array in shared memory, so a request
 * neither parses XML nor copies the array.
 *
 * The cache file name contains the source file's mtime and size and the loader's own file
 * mtime, so a data sync or a code change gets a new file (old ones are removed). Nothing
 * is cached when the loader returns an empty array (missing or broken XML), and every error
 * falls back to calling the loader directly: worst case is the old speed, never a broken page.
 * /tmp is the container's tmpfs, so each php container builds its own cache on first use.
 */

const MNG_CACHE_DIR = '/tmp/mng-cache';

function mng_cached(string $name, string $src, callable $load): array {
    $st = @stat($src);
    if ($st === false) return $load($src);
    $codeFile  = (new ReflectionFunction(Closure::fromCallable($load)))->getFileName();
    $codeMtime = $codeFile ? (int)@filemtime($codeFile) : 0;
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
