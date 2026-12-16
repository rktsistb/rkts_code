<?php
/**
 * mng_acindex.php — builds the autocomplete index on the server (rkts_code addition, not upstream)
 * ------------------------------------------------------------------------------------------------
 * index.php's autocomplete (AcIndex) reads ac_keys.tsv + ac_keys.idx, which the maintainer built
 * with indices.py and committed to mng_data. Here php builds the same two files from root.xml
 * (byte-identical to indices.py's output, checked against the committed files), so they can't go
 * stale and nobody has to run anything:
 *
 *   ac_keys.tsv  sorted lines  key \t sortkey \t ref \t unicode \t transcript \t cyrillic
 *                key = u:<unicode> | c:<lowercase cyrillic> | t:<normalizeTranscript> | f:<normalizeFuzzy>
 *                (each incl. the variants of its type; t/f of transcript and transcript2);
 *                sortkey = transcriptSortKey() of the transcript without and with a final n,
 *                chr(48 + rank), unknown characters 'z'; transcript shown = exact_transcript,
 *                else transcript, else transcript2
 *   ac_keys.idx  uint32 LE byte offset of each line
 *
 * Built after the response by the first ?ac=1 request that finds no current index, into
 * MNG_ACINDEX_DIR/ac-<signature>/ (signature: root.xml mtime and size, this file and index.php,
 * whose normalization functions it uses). Until then the committed xml/ac_keys.* are used if
 * present. Lives in the mng_defsearch volume, next to the definition search index (~36 MB).
 */

const MNG_ACINDEX_DIR = __DIR__ . '/cache';

function mng_acindex_signature(string $rootXml): string {
    $sig = @filemtime($rootXml) . ':' . @filesize($rootXml) . '|' . @filemtime(__FILE__) . '|'
         . @filemtime(__DIR__ . '/index.php');
    return substr(md5($sig), 0, 16);
}

/** Directory with a current ac_keys.tsv/.idx: the built one, else $xmlDir (committed files) while it's built. */
function mng_acindex_dir(string $xmlDir, string $rootXml): string {
    if (!is_file($rootXml)) return $xmlDir;
    $dir = MNG_ACINDEX_DIR . '/ac-' . mng_acindex_signature($rootXml);
    if (is_file($dir . '/ac_keys.idx')) return $dir;
    register_shutdown_function('mng_acindex_build', $rootXml, $dir);
    return $xmlDir;
}

function mng_acindex_sortkey(string $transcript): string {
    $s = '';
    foreach (transcriptSortKey($transcript) as $rank) $s .= $rank === 99 ? 'z' : chr(48 + $rank);
    return $s;
}

/** The index lines for root.xml, sorted bytewise (as AcIndex's binary search expects). */
function mng_acindex_lines(string $rootXml): array {
    $lines = [];
    foreach (loadRoots($rootXml) as $r) {
        $tr    = $r['transcript'] !== '' ? $r['transcript'] : $r['transcript2'];
        $shown = $r['exact_transcript'] !== '' ? $r['exact_transcript'] : $tr;
        $tail  = "\t" . mng_acindex_sortkey(stripTrailingN($tr)) . ' ' . mng_acindex_sortkey($tr)
               . "\t{$r['ref']}\t{$r['unicode']}\t$shown\t{$r['cyrillic']}";
        $uni = [$r['unicode']];
        $cyr = [$r['cyrillic']];
        $trs = [$r['transcript'], $r['transcript2']];
        foreach ($r['variants'] as $v) {
            if ($v['type'] === 'unicode')    $uni[] = $v['value'];
            if ($v['type'] === 'cyrillic')   $cyr[] = $v['value'];
            if ($v['type'] === 'transcript') $trs[] = $v['value'];
        }
        $keys = [];
        foreach ($uni as $x) if ($x !== '') $keys['u:' . $x] = true;
        foreach ($cyr as $x) if ($x !== '') $keys['c:' . mb_strtolower($x, 'UTF-8')] = true;
        foreach ($trs as $x) {
            if ($x === '') continue;
            $keys['t:' . normalizeTranscript($x)] = true;
            $keys['f:' . normalizeFuzzy($x)]      = true;
        }
        foreach ($keys as $k => $_) $lines[] = $k . $tail;
    }
    sort($lines, SORT_STRING);
    return $lines;
}

/** Builds $dir after the response has been sent; one build at a time, old index directories removed. */
function mng_acindex_build(string $rootXml, string $dir): void {
    if (function_exists('fastcgi_finish_request')) fastcgi_finish_request();
    if (!is_dir(MNG_ACINDEX_DIR) || !is_writable(MNG_ACINDEX_DIR)) return;
    $lock = @fopen(MNG_ACINDEX_DIR . '/.acbuild.lock', 'c');
    if (!$lock || !flock($lock, LOCK_EX | LOCK_NB)) return;     // another worker is building
    if (is_file($dir . '/ac_keys.idx')) return;

    ini_set('memory_limit', '512M');
    set_time_limit(300);
    $tmp = MNG_ACINDEX_DIR . '/.acbuild-' . getmypid();
    $t   = hrtime(true);
    try {
        $lines = mng_acindex_lines($rootXml);
        if (!$lines) throw new RuntimeException('no entries in ' . basename($rootXml));
        if (!is_dir($tmp) && !mkdir($tmp)) throw new RuntimeException("mkdir $tmp failed");
        $tsv = fopen($tmp . '/ac_keys.tsv', 'wb');
        $offsets = [];
        $pos = 0;
        foreach ($lines as $line) {
            $offsets[] = $pos;
            $pos += fwrite($tsv, $line . "\n");
        }
        fclose($tsv);
        if ($pos !== (int)filesize($tmp . '/ac_keys.tsv')) throw new RuntimeException('short write');
        file_put_contents($tmp . '/ac_keys.idx', pack('V*', ...$offsets));
        if (!rename($tmp, $dir)) throw new RuntimeException("rename to $dir failed");
    } catch (Throwable $e) {
        error_log('mng_acindex: build failed: ' . $e->getMessage());
        @unlink($tmp . '/ac_keys.tsv');
        @unlink($tmp . '/ac_keys.idx');
        @rmdir($tmp);
        return;
    }
    foreach (glob(MNG_ACINDEX_DIR . '/ac-*', GLOB_ONLYDIR) ?: [] as $old) {
        if ($old === $dir) continue;
        @unlink($old . '/ac_keys.tsv');
        @unlink($old . '/ac_keys.idx');
        @rmdir($old);
    }
    error_log(sprintf('mng_acindex: built %s (%d lines, %.1f s)', basename($dir), count($offsets),
                      (hrtime(true) - $t) / 1e9));
}
