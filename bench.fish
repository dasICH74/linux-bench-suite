# ~/.config/fish/conf.d/bench.fish
# PC-Henning Benchmark-Helfer — v11.5 (29.12.2026)
#
#   bench-context [DIR]           Systemkontext in ein Verzeichnis schreiben
#   bench-baseline [TAG]          kurzer Snapshot (~/bench/<ts>-<TAG>)
#   bench-run [-t TAG] [-q] [-D N] Suite laufen lassen (~/bench/<ts>-<TAG>/)
#   bench-compare DIR_A DIR_B     zwei Läufe gegenüberstellen
#   bench-spread DIR...           Median/Streuung über N Läufe (results.csv)
#   bench-mangohud CSV...         MangoHud-CSV: avg FPS, 1% Low, p99 Frame-Zeit
#
# Benötigt (Arch/CachyOS):
#   sudo pacman -S --needed inxi lm_sensors sysbench p7zip stress-ng fio \
#        vulkan-tools vkmark glmark2 rt-tests
# Vor den Läufen einmal `sudo -v` (dmidecode/cyclictest brauchen root).
# Fehlende Tools werden übersprungen und als "nan" eingetragen.
# bench-baseline/bench-context: beide brauchen einen FRISCHEN sudo-Zeitstempel
# fuer dmidecode — sonst steht nur "Ein Passwort ist notwendig" im File.
#
# Quellen (fish-Doku, Stand fish 4.9.3/4.10.0):
#   [1] https://fishshell.com/docs/current/language.html
#       Kommandosubstitution trennt an Zeilenumbrüchen; "$(...)" trennt nicht;
#       conf.d-Snippets laufen bei jedem Shellstart, config.fish danach;
#       last_pid = PID des letzten Hintergrundprozesses; fish_pid = PID der Shell.
#   [2] https://fishshell.com/docs/current/cmds/string-collect.html
#       string collect: mehrzeilige Ausgabe als EIN Argument.
#   [3] https://fishshell.com/docs/current/cmds/disown.html
#       disown: Job läuft weiter, fish verliert das Wissen; fish schickt Jobs SIGHUP.
#   [4] https://fishshell.com/docs/current/cmds/status.html
#       status is-interactive / is-login.
#   [5] https://fishshell.com/docs/current/cmds/argparse.html
#   [6] https://fishshell.com/docs/current/cmds/fish.html   (fish --no-execute)
#   [7] https://fishshell.com/docs/current/cmds/fish_indent.html (--check)
#   [8] https://fishshell.com/docs/current/cmds/jobs.html   (jobs -p/-l)
#   [9] https://fishshell.com/docs/current/cmds/read.html
#       read ohne Variablennamen ist für Konsoleneingabe — NICHT für stdin aus Pipes.
#
# Historie:
#   v11.1  latency_max = Maximum über alle cyclictest-Threads, ganzzahlig
#          (cyclictest druckt nullgepolstert; erste Spalte war nur Thread 0).
#          cyclictest-Rohausgabe wird als cyclictest.log gesichert.
#   v11.2  bench-context warnt bei leerem dmidecode-File (fehlender sudo-Stempel);
#          bench-spread: Median/Spannweite/Streuung über N Läufe.
#   v11.3  bench-run erneuert den sudo-Zeitstempel interaktiv selbst (sudo -v),
#          statt bei fehlendem Stempel nur zu warnen — cyclictest fällt nicht
#          mehr still aus, wenn sudo -v vergessen oder abgelaufen ist.
#   v11.4  bench-run: -D/--cyclictest-duration (Default 15 s, 5-300), Timeout
#          skaliert mit; bench-mangohud wertet MangoHud-CSV aus
#          (avg FPS, 1% Low, p99/Median Frame-Zeit).
#
#   v11.5  bench-run: Boot-Aufschlüsselung (firmware/loader/kernel/initrd/userspace), systemd-analyze.log

# Syntaxprüfung nach jeder Änderung:
#   fish --no-execute ~/.config/fish/conf.d/bench.fish
#   fish_indent --check ~/.config/fish/conf.d/bench.fish

# [1] conf.d wird bei JEDEM Shellstart gelesen; config.fish danach.
# Ein dort gesetztes BENCH_DIR darf nicht überschrieben werden.
set -q BENCH_DIR; or set -g BENCH_DIR $HOME/bench

function __bench_val --argument-names text pattern --description 'Erste Capture-Gruppe aus Text, sonst nan'
    if test -z "$text"
        echo nan
        return
    end
    set -l m (string match -r -- $pattern "$text")
    if test (count $m) -ge 2
        echo $m[2]
    else
        echo nan
    end
end

function __bench_bw --description 'fio-Bandbreite aus Arg 1 (mehrzeilig), normiert auf MiB/s'
    set -lx LC_ALL C
    set -l in "$argv[1]"
    test -n "$in"; or begin
        echo nan
        return
    end
    set -l m (string match -r -- 'bw=([0-9.]+)([KMGTP]i?B|B)/s' $in)
    if test (count $m) -lt 3
        echo nan
        return
    end
    set -l v $m[2]
    switch $m[3]
        case KiB KB
            set v (math "$v / 1024")
        case GiB GB
            set v (math "$v * 1024")
        case TiB TB
            set v (math "$v * 1024 * 1024")
        case PiB PB
            set v (math "$v * 1024 * 1024 * 1024")
        case B
            set v (math "$v / 1048576")
    end
    string match -q -r '^[0-9]+(\.[0-9]+)?$' -- $v; or begin
        echo nan
        return
    end
    printf '%.1f\n' $v
end

function __bench_add --argument-names file metric value unit dir --description 'CSV-Zeile anhängen'
    test -n "$value"; or set value nan
    printf '%s,%s,%s,%s\n' "$metric" "$value" "$unit" "$dir" >>$file
end

function __bench_sampler --description 'Sekündlich epoch + höchste Sensor-Temperatur nach stdout'
    while true
        set -l v (sensors 2>/dev/null | grep -E 'Tctl|Tccd|edge:|junction:|Composite:' \
            | awk '{print $2}' | sed 's/[+°C]//g' | grep -E '^[0-9.]+$' | sort -n | tail -1)
        test -n "$v"; or set v nan
        echo (date +%s) $v
        sleep 1
    end
end

function __bench_start_sampler --argument-names logfile pidfile --description 'Sampler als eigene Sitzung starten, PID aus dem Prozess selbst'
    test -n "$logfile"; or set logfile /dev/null
    set -l pf $pidfile
    test -n "$pf"; or set pf $BENCH_DIR/.sampler.pid
    rm -f $pf
    # [1] $fish_pid wird in der inneren fish expandiert; \$ escaped die äußere.
    # [3] setsid statt disown: löst den Sampler aus der Jobkontrolle.
    setsid timeout --signal=KILL 3600 fish -c "echo \$fish_pid > $pf; __bench_sampler" >$logfile 2>/dev/null &
    for i in (seq 30)
        sleep 0.1
        test -s $pf; and break
    end
    test -s $pf; and cat $pf
end

function bench-context --description 'Systemkontext in Verzeichnis schreiben'
    set -l d $argv[1]
    test -n "$d"; or set d $BENCH_DIR/(date +%Y%m%d-%H%M%S)-context
    mkdir -p $d
    type -q inxi; and inxi -Fxxxz >$d/inxi.txt 2>&1
    cat /proc/cmdline >$d/cmdline.txt 2>/dev/null
    type -q scxctl; and scxctl get >$d/scx.txt 2>&1
    type -q powerprofilesctl; and powerprofilesctl get >$d/powerprofile.txt 2>&1
    type -q cpupower; and cpupower frequency-info >$d/cpupower.txt 2>&1
    cat /sys/devices/system/cpu/amd_pstate/status >$d/amd_pstate.txt 2>/dev/null
    # v11.2: ohne frischen sudo-Stempel schreibt sudo -n nur die Fehlermeldung.
    sudo -n dmidecode -t memory >$d/dmidecode-memory.txt 2>&1
    grep -q 'Memory Device' $d/dmidecode-memory.txt; or echo "  ! dmidecode ohne Daten — vorher sudo -v ausführen" >&2
    type -q sensors; and sensors >$d/sensors-idle.txt 2>&1
    mount | grep -E ' on / ' >$d/mount.txt
    echo $d
end

function bench-baseline --description 'Kurzer System-Snapshot in ~/bench/'
    set -l tag default
    set -q argv[1]; and set tag $argv[1]
    set -l d $BENCH_DIR/(date +%Y%m%d-%H%M%S)-$tag
    bench-context $d >/dev/null
    type -q systemd-analyze; and systemd-analyze >$d/boot.txt 2>&1
    btrfs filesystem usage / >$d/btrfs.txt 2>&1
    echo "Snapshot: $d"
    grep -E 'Size|Configured Memory Speed|Part Number' $d/dmidecode-memory.txt 2>/dev/null | head -20
end

function bench-run --description 'Benchmark-Suite ausführen (results.csv je Lauf)'
    # [5] argparse braucht das abschließende '-- $argv'
    argparse -n bench-run 't/tag=' q/quick h/help \
        'd/cyclictest-duration=!_validate_int --min 5 --max 300' -- $argv
    or return 1
    if set -q _flag_help
        echo "bench-run [-t TAG] [-q] [-D N]"
        echo "  -t TAG   Verzeichnis-Suffix (~/bench/<timestamp>-<TAG>)"
        echo "  -q       kurz: stress-ng 30 s, kein fio, kein cyclictest"
        echo "  -D N     cyclictest-Dauer in s (Default 15, 5-300; -D 60 senkt die Streuung)"
        return 0
    end

    # Dezimalpunkt statt Komma (awk/printf/sensors) — sonst bricht der Parser.
    set -lx LC_ALL C

    set -l tag default
    set -q _flag_tag; and set tag $_flag_tag
    set -l quick 0
    set -q _flag_quick; and set quick 1
    set -l cdur 15
    set -q _flag_cyclictest_duration; and set cdur $_flag_cyclictest_duration

    mkdir -p $BENCH_DIR
    set -l d $BENCH_DIR/(date +%Y%m%d-%H%M%S)-$tag
    mkdir -p $d
    set -l csv $d/results.csv
    printf 'metric,value,unit,dir\n' >$csv

    for t in sysbench 7z stress-ng fio vkmark glmark2 cyclictest
        type -q $t; or echo "  ! fehlt: $t"
    end

    # [4] sudo-Zeitstempel prüfen; in interaktiver Sitzung selbst erneuern (v11.3).
    # Nicht-interaktiv (Script/Cron): nur warnen, niemals auf ein Passwort warten.
    set -l have_sudo 0
    sudo -n true 2>/dev/null; and set have_sudo 1
    if test $have_sudo -eq 0; and status is-interactive
        echo "  sudo-Zeitstempel fehlt — bitte Passwort eingeben"
        sudo -v; and set have_sudo 1
    end
    test $have_sudo -eq 1; or echo "  ! sudo-Zeitstempel fehlt (sudo -v) – cyclictest/dmidecode entfallen"

    bench-context $d >/dev/null

    # --- Latenz zuerst, solange der sudo-Zeitstempel frisch ist ---
    if test $quick -eq 0; and type -q cyclictest; and test $have_sudo -eq 1
        # [1][2] Ausgabe mit string collect als EIN Argument sammeln
        set -l o (timeout --signal=KILL (math "$cdur + 45") sudo -n cyclictest -m -Sp80 -i1000 -t -h400 -D $cdur -q 2>&1 | string collect)
        printf '%s\n' $o >$d/cyclictest.log
        # cyclictest druckt "Max Latencies: 00195 00203 ..." (nullgepolstert,
        # ein Wert pro Thread). Maximum ueber ALLE Threads, ganzzahlig.
        set -l lmax (printf '%s\n' $o | awk '/[Mm]ax [Ll]atencies:/{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+$/ && $i+0>m) m=$i+0} END{if(m>0) print m; else print "nan"}')
        __bench_add $csv latency_max $lmax us lower
    else
        __bench_add $csv latency_max nan us lower
    end

    # --- CPU ---
    if type -q sysbench
        set -l o (timeout --signal=KILL 120 sysbench cpu --cpu-max-prime=20000 --threads=1 --time=30 run 2>&1 | string collect)
        __bench_add $csv cpu_single_events (__bench_val "$o" 'events per second:\s+([0-9.]+)') evs higher
        set -l o (timeout --signal=KILL 120 sysbench cpu --cpu-max-prime=20000 --threads=(nproc) --time=30 run 2>&1 | string collect)
        __bench_add $csv cpu_multi_events (__bench_val "$o" 'events per second:\s+([0-9.]+)') evs higher
        set -l o (timeout --signal=KILL 120 sysbench memory --threads=(nproc) --time=30 run 2>&1 | string collect)
        __bench_add $csv mem_bandwidth (__bench_val "$o" '\(([0-9.]+)\s*MiB/sec') mibs higher
    else
        __bench_add $csv cpu_single_events nan evs higher
        __bench_add $csv cpu_multi_events nan evs higher
        __bench_add $csv mem_bandwidth nan mibs higher
    end

    if type -q 7z
        set -l o (timeout --signal=KILL 300 7z b (printf -- '-mmt%s' (nproc)) 2>/dev/null | string collect)
        printf '%s\n' $o >$d/7z.log
        set -l m (echo "$o" | awk '/^Tot:/{for(i=2;i<=NF;i++) s+=$i} END{if (s>0) printf "%.0f", s; else print "nan"}')
        __bench_add $csv cpu_7zip_mips $m mips higher
    else
        __bench_add $csv cpu_7zip_mips nan mips higher
    end

    # --- stress + Temperatur ---
    set -l stime 60
    test $quick -eq 1; and set stime 30
    if type -q stress-ng
        set -l tlog $d/temps.log
        set -l spid (__bench_start_sampler $tlog $d/sampler.pid)
        set -l o (timeout --signal=KILL (math "$stime + 60") stress-ng --cpu (nproc) --cpu-method matrixprod --timeout (printf '%ss' $stime) --metrics-brief 2>&1 | string collect)
        printf '%s\n' $o >$d/stress.log
        test -n "$spid"; and kill $spid 2>/dev/null
        set -l bogo (echo "$o" | awk '/metrc:/ && / cpu /{for(i=1;i<=NF;i++) if ($i=="cpu"){print $(i+5); exit}}')
        test -n "$bogo"; or set bogo nan
        __bench_add $csv stress_bogo_ops $bogo ops/s higher
        set -l tmax (awk '{if ($2+0>m) m=$2+0} END{if (m>0) print m; else print "nan"}' $tlog)
        __bench_add $csv temp_max_stress $tmax C lower
    else
        __bench_add $csv stress_bogo_ops nan ops/s higher
        __bench_add $csv temp_max_stress nan C lower
    end

    # --- Storage (nur voll) ---
    if test $quick -eq 0; and type -q fio
        set -l f $BENCH_DIR/fio.test
        timeout --signal=KILL 600 fio --name=seqwrite --filename=$f --size=2G --rw=write --bs=1M \
            --iodepth=32 --ioengine=libaio --direct=1 --group_reporting >$d/fio_seqwrite.log 2>&1
        timeout --signal=KILL 600 fio --name=seqread --filename=$f --size=2G --rw=read --bs=1M \
            --iodepth=32 --ioengine=libaio --direct=1 --group_reporting >$d/fio_seqread.log 2>&1
        __bench_add $csv nvme_seqread (__bench_bw "$(command cat $d/fio_seqread.log)") MiB/s higher
        timeout --signal=KILL 600 fio --name=randread --filename=$f --size=2G --rw=randread --bs=4k \
            --iodepth=32 --ioengine=libaio --direct=1 --group_reporting >$d/fio_randread.log 2>&1
        __bench_add $csv nvme_randread (__bench_bw "$(command cat $d/fio_randread.log)") MiB/s higher
        rm -f $f
    else
        __bench_add $csv nvme_seqread nan MiB/s higher
        __bench_add $csv nvme_randread nan MiB/s higher
    end

    # --- GPU (braucht Wayland-Session) ---
    if type -q vkmark
        set -l o (timeout --signal=KILL 300 vkmark 2>&1 | string collect)
        printf '%s\n' $o >$d/vkmark.log
        __bench_add $csv gpu_vkmark (__bench_val "$o" 'Score:\s*([0-9]+)') score higher
    else
        __bench_add $csv gpu_vkmark nan score higher
    end
    if type -q glmark2
        set -l o (timeout --signal=KILL 600 glmark2 2>&1 | string collect)
        printf '%s\n' $o >$d/glmark2.log
        __bench_add $csv gpu_glmark2 (__bench_val "$o" 'Score:\s*([0-9]+)') score higher
    else
        __bench_add $csv gpu_glmark2 nan score higher
    end

    # --- Boot ---
    if type -q systemd-analyze
        set -l o (systemd-analyze 2>&1 | head -2 | string collect)
        printf '%s\n' $o >$d/systemd-analyze.log
        __bench_add $csv boot_seconds (__bench_val "$o" '=\s*([0-9.]+)s') s lower
        __bench_add $csv boot_firmware (__bench_val "$o" '([0-9.]+)s \(firmware\)') s lower
        __bench_add $csv boot_loader (__bench_val "$o" '([0-9.]+)s \(loader\)') s lower
        __bench_add $csv boot_kernel (__bench_val "$o" '([0-9.]+)s \(kernel\)') s lower
        __bench_add $csv boot_initrd (__bench_val "$o" '([0-9.]+)s \(initrd\)') s lower
        __bench_add $csv boot_userspace (__bench_val "$o" '([0-9.]+)s \(userspace\)') s lower
    else
        __bench_add $csv boot_seconds nan s lower
        __bench_add $csv boot_firmware nan s lower
        __bench_add $csv boot_loader nan s lower
        __bench_add $csv boot_kernel nan s lower
        __bench_add $csv boot_initrd nan s lower
        __bench_add $csv boot_userspace nan s lower
    end

    echo "Lauf: $d"
    column -t -s, $csv
end

function bench-compare --description 'Zwei bench-run-Läufe vergleichen'
    if test (count $argv) -lt 2
        echo "Usage: bench-compare A_dir B_dir"
        return 1
    end
    set -lx LC_ALL C
    set -l a $argv[1]/results.csv
    set -l b $argv[2]/results.csv
    test -f $a; or begin
        echo "fehlt: $a"
        return 1
    end
    test -f $b; or begin
        echo "fehlt: $b"
        return 1
    end
    awk -F, '
        BEGIN { printf "%-22s %14s %14s %10s %s\n", "metric", "A", "B", "delta", "Bewertung" }
        FNR==NR { if (FNR>1 && $2!="nan") A[$1]=$2; next }
        FNR>1 {
            m=$1; bv=$2; unit=$3; dir=$4;
            av=(m in A)?A[m]:"nan";
            if (av=="nan" || bv=="nan" || av+0==0) { delta="n/a"; bew="n/a" }
            else {
                d=(bv-av)/av*100;
                delta=sprintf("%+.1f%%", d);
                if (dir=="lower") bew=(bv<av)?"besser":((bv>av)?"schlechter":"gleich");
                else bew=(bv>av)?"besser":((bv<av)?"schlechter":"gleich");
            }
            printf "%-22s %14s %14s %10s %s (%s)\n", m, av, bv, delta, unit, bew
        }' $a $b
end

function bench-spread --description 'Median/Spannweite/Streuung über N bench-run-Läufe'
    if test (count $argv) -lt 2
        echo "Usage: bench-spread DIR_A DIR_B [DIR_C ...]"
        echo "  Verzeichnisse (oder results.csv-Dateien) der Läufe"
        return 1
    end
    set -lx LC_ALL C
    set -l files
    for x in $argv
        if test -f "$x/results.csv"
            set -a files "$x/results.csv"
        else if test -f "$x"
            set -a files "$x"
        else
            echo "fehlt: $x/results.csv"
            return 1
        end
    end
    awk -F, '
        FNR==1 { next }
        {
            m=$1
            if ($2=="nan" || $2=="") next
            if (!(m in seen)) { seen[m]=1; order[++k]=m }
            n[m]++; vals[m, n[m]]=$2+0; unitof[m]=$3; dirof[m]=$4
        }
        END {
            printf "%-22s %3s %14s %14s %14s %10s %s\n", "metric","N","min","median","max","Streuung","unit"
            for (i=1;i<=k;i++) {
                m=order[i]; c=n[m]
                if (c==0) continue
                for (j=1;j<=c;j++) a[j]=vals[m,j]
                for (j=2;j<=c;j++) {
                    key=a[j]; t=j-1
                    while (t>=1 && a[t]>key) { a[t+1]=a[t]; t-- }
                    a[t+1]=key
                }
                med = (c % 2) ? a[(c+1)/2] : (a[c/2]+a[c/2+1])/2
                spread = (med>0) ? (a[c]-a[1])/med*100 : 0
                printf "%-22s %3d %14.2f %14.2f %14.2f %9.2f%% %s\n", m, c, a[1], med, a[c], spread, unitof[m]
            }
        }' $files
end

function bench-mangohud --description 'MangoHud-CSV auswerten: avg FPS, 1% Low, p99/Median Frame-Zeit'
    if test (count $argv) -lt 1
        echo "Usage: bench-mangohud CSV [CSV2 ...]"
        echo "  Spalten fps/frametime im MangoHud-CSV (frametime in ms)"
        return 1
    end
    set -lx LC_ALL C
    for f in $argv
        if not test -f "$f"
            echo "fehlt: $f"
            continue
        end
        awk -F, '
            NR==1 {
                for (i=1;i<=NF;i++) {
                    gsub(/^[ \r]+|[ \r]+$/, "", $i)
                    if ($i=="fps") fi=i
                    if ($i=="frametime") ti=i
                }
                if (!fi || !ti) { printf "%-40s kein fps/frametime-Header\n", FILENAME; exit 1 }
                next
            }
            NF>=ti && $ti+0>0 { n++; s+=$ti+0; a[n]=$ti+0 }
            END {
                if (n==0) { printf "%-40s keine Daten\n", FILENAME; exit }
                for (i=2;i<=n;i++) {
                    key=a[i]; j=i-1
                    while (j>=1 && a[j]<key) { a[j+1]=a[j]; j-- }
                    a[j+1]=key
                }
                med=(n%2) ? a[(n+1)/2] : (a[n/2]+a[n/2+1])/2
                k=int(n*0.01); if (k<1) k=1
                w=0; for (i=1;i<=k;i++) w+=a[i]
                printf "%-40s n=%6d  avg=%7.1f FPS  1%%Low=%7.1f FPS  p99=%7.2f ms  median=%6.2f ms\n", FILENAME, n, 1000/(s/n), 1000/(w/k), a[k], med
            }' "$f"
    end
end
