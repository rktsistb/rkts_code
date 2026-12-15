<?php
/**
 * mng_defsearch.php — SQLite candidate index for indices.php (rkts_code addition, not upstream)
 * ----------------------------------------------------------------------------------------------
 * indices.php used to json_decode all indices/def_index_*.json (~108 MB) on every search.
 * mng_defsearch_rows() instead yields only the rows whose text can contain the query, from an
 * SQLite database built from the same JSON:
 *
 *   row(id, dico, json, t)  every JSON row, id = global order (files in glob order, rows in file
 *                           order); t = mb_strtolower(def) and the mb_strtolower(def) of every
 *                           example, newline-joined (exactly the texts indices.php compares)
 *   txt(rowid, t)           contentless FTS5 trigram index over the same t
 *
 * A query of 3+ characters becomes "all its trigrams present" (FTS5); a shorter one is an
 * instr() scan over row.t (no index, but no JSON decoding either). Both give a superset of the
 * real matches; indices.php's own check then runs on these rows as before, in the same order,
 * so results are unchanged. A missing/stale database or any error uses the JSON files as before. The database is (re)built after the response is sent, by the first search that
 * finds it missing; its name contains a signature of the JSON files (names, mtimes, sizes) and
 * of this file, so a data sync or a code change triggers a rebuild. It lives in MNG_DEFSEARCH_DIR,
 * a volume only php writes to (~170 MB).
 */

const MNG_DEFSEARCH_DIR = __DIR__ . '/cache';

function mng_defsearch_signature(array $files): string {
    $sig = (string)@filemtime(__FILE__);
    foreach ($files as $f) $sig .= '|' . basename($f) . ':' . @filemtime($f) . ':' . @filesize($f);
    return substr(md5($sig), 0, 16);
}

/** [dico, row] pairs for searchDefinitions(), in file order; candidates only when the database is usable. */
function mng_defsearch_rows(string $indicesDir, string $qLower, array $dicos): Generator {
    $files = glob($indicesDir . '/def_index_*.json') ?: [];
    $db    = MNG_DEFSEARCH_DIR . '/defs-' . mng_defsearch_signature($files) . '.sqlite';
    $chars = mb_str_split($qLower, 1, 'UTF-8');

    $stmt = null;
    if ($chars && is_file($db)) {
        try {
            $pdo = new PDO('sqlite:' . $db, null, null, [
                PDO::ATTR_ERRMODE         => PDO::ERRMODE_EXCEPTION,
                PDO::SQLITE_ATTR_OPEN_FLAGS => PDO::SQLITE_OPEN_READONLY,
            ]);
            // dictionary filter in SQL too (the PHP check below stays): a short query on one
            // small dictionary then only scans that dictionary's rows (index row_dico)
            $in   = $dicos ? ' AND r.dico IN (' . implode(',', array_fill(0, count($dicos), '?')) . ')' : '';
            if (count($chars) >= 3) {
                $grams = [];
                for ($i = 0; $i + 3 <= count($chars); $i++) {
                    $g = implode('', array_slice($chars, $i, 3));
                    $grams[$g] = '"' . str_replace('"', '""', $g) . '"';
                }
                $stmt = $pdo->prepare("SELECT r.dico, r.json FROM txt JOIN row r ON r.id = txt.rowid
                                       WHERE txt MATCH ?$in ORDER BY r.id");
                $stmt->execute([implode(' AND ', $grams), ...$dicos]);
            } else {
                $stmt = $pdo->prepare("SELECT r.dico, r.json FROM row r WHERE instr(r.t, ?) > 0$in ORDER BY r.id");
                $stmt->execute([$qLower, ...$dicos]);
            }
        } catch (Throwable $e) {
            // nothing else writes to the database, so an error means it's damaged: drop it, the next search rebuilds
            error_log('mng_defsearch: ' . $e->getMessage() . ', using the JSON files, database removed');
            $stmt = null;
            $pdo  = null;
            @unlink($db);
        }
    } elseif (!is_file($db) && $files) {
        register_shutdown_function('mng_defsearch_build', $files, $db);
    }

    if ($stmt !== null) {
        try {
            foreach ($stmt as [$dico, $json]) {
                if ($dicos && !in_array($dico, $dicos, true)) continue;
                yield [$dico, json_decode($json, true)];
            }
        } catch (PDOException $e) {
            // damaged while reading: this one result list stays incomplete, the next search rebuilds
            error_log('mng_defsearch: ' . $e->getMessage() . ' while reading, database removed');
            @unlink($db);
        }
        return;
    }

    // JSON files, as upstream
    foreach ($files as $file) {
        $dico = preg_replace('/^def_index_|\.json$/', '', basename($file));
        if ($dicos && !in_array($dico, $dicos, true)) continue;
        foreach (json_decode(file_get_contents($file), true) ?? [] as $row) yield [$dico, $row];
    }
}

/** Builds $db from $files after the response has been sent; one build at a time, old databases removed. */
function mng_defsearch_build(array $files, string $db): void {
    if (function_exists('fastcgi_finish_request')) fastcgi_finish_request();
    if (!is_dir(MNG_DEFSEARCH_DIR) || !is_writable(MNG_DEFSEARCH_DIR)) return;
    $lock = @fopen(MNG_DEFSEARCH_DIR . '/.build.lock', 'c');
    if (!$lock || !flock($lock, LOCK_EX | LOCK_NB)) return;     // another worker is building
    if (is_file($db)) return;

    ini_set('memory_limit', '512M');
    set_time_limit(600);
    $tmp = MNG_DEFSEARCH_DIR . '/.build-' . getmypid() . '.sqlite';
    @unlink($tmp);
    $t = hrtime(true);
    try {
        $pdo = new PDO('sqlite:' . $tmp, null, null, [PDO::ATTR_ERRMODE => PDO::ERRMODE_EXCEPTION]);
        $pdo->exec("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF;
            CREATE TABLE row(id INTEGER PRIMARY KEY, dico TEXT NOT NULL, json TEXT NOT NULL, t TEXT NOT NULL);
            CREATE VIRTUAL TABLE txt USING fts5(t, content='', detail='none',
                                                tokenize='trigram case_sensitive 1');");
        $pdo->beginTransaction();
        $insRow = $pdo->prepare('INSERT INTO row(id, dico, json, t) VALUES (?, ?, ?, ?)');
        $insTxt = $pdo->prepare('INSERT INTO txt(rowid, t) VALUES (?, ?)');
        $id = 0;
        foreach ($files as $file) {
            $dico = preg_replace('/^def_index_|\.json$/', '', basename($file));
            $rows = json_decode(file_get_contents($file), true);
            if (!is_array($rows)) throw new RuntimeException(basename($file) . ' is not a JSON array');
            foreach ($rows as $row) {
                $id++;
                $text = [mb_strtolower($row['def'] ?? '', 'UTF-8')];
                foreach ($row['examples'] ?? [] as $ex) $text[] = mb_strtolower($ex['def'] ?? '', 'UTF-8');
                $text = implode("\n", $text);
                $insRow->execute([$id, $dico, json_encode($row, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES), $text]);
                $insTxt->execute([$id, $text]);
            }
            unset($rows);
        }
        $pdo->commit();
        $pdo->exec("CREATE INDEX row_dico ON row(dico, id); INSERT INTO txt(txt) VALUES ('optimize'); ANALYZE;");
        $pdo = null;
        if (!rename($tmp, $db)) throw new RuntimeException("rename to $db failed");
    } catch (Throwable $e) {
        error_log('mng_defsearch: build failed: ' . $e->getMessage());
        @unlink($tmp);
        return;
    }
    foreach (glob(MNG_DEFSEARCH_DIR . '/defs-*.sqlite') ?: [] as $old) {
        if ($old !== $db) @unlink($old);
    }
    error_log(sprintf('mng_defsearch: built %s (%d rows, %.1f s)', basename($db), $id, (hrtime(true) - $t) / 1e9));
}
