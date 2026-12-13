#!/usr/bin/env wish
# タグや entity の直後の改行の扱い (GH-326) を、従来の動作と新しい規則とで
# 並べて見る。
#
#   ./gui.tcl            (または wish gui.tcl)
#
# 左の一覧で examples/*.yatt を選ぶと、上にテンプレート、下に
# 従来の動作 (compat_newline_cut) と新しい規則 (既定) の出力が並びます。
# テンプレートはその場で編集できます。
#
# 変更案を試す時は、別の作業ツリーの YATT での出力を 3 つ目の枠に出せます:
#   NEWLINE_LAB_ALSO='名前=/path/to/lib' ./gui.tcl     (/path/to/lib/YATT を使う)
#   NEWLINE_LAB_ALSO='案A=/path/a;案B=/path/b' ./gui.tcl   (; で区切って複数)
#
#   Ctrl-Return  実行 (保存しない)
#   Ctrl-s       保存して実行

package require Tk

set ::dir [file dirname [file normalize [info script]]]
set ::tryPl [file join $::dir try.pl]
set ::exDir [file join $::dir examples]
set ::variants {compat new}
array set ::desc {
    compat "従来の動作 (compat_newline_cut)"
    new    "新しい規則 (既定)"
}
array set ::alsoLib {}
if {[info exists ::env(NEWLINE_LAB_ALSO)] && $::env(NEWLINE_LAB_ALSO) ne ""} {
    # 「名前=LIBDIR」を ; で区切って、いくつでも
    set n 0
    foreach spec [split $::env(NEWLINE_LAB_ALSO) ";"] {
        set spec [string trim $spec]
        if {$spec eq ""} continue
        set i [string first = $spec]
        set v also[incr n]
        set ::alsoLib($v) [string range $spec [expr {$i+1}] end]
        lappend ::variants $v
        set ::desc($v) [string range $spec 0 [expr {$i-1}]]
    }
}
set ::showCode 0
set ::showNl 1
set ::stacked 0
set ::args ""
set ::curFile ""
set ::status ""
array set ::raw {}

wm title . "newline-lab"
wm geometry . 1500x850

# ---- toolbar ----
ttk::frame .tb -padding 4
ttk::button .tb.run -text "実行 (Ctrl-Return)" -command runAll
ttk::button .tb.save -text "保存して実行 (Ctrl-s)" -command saveAndRun
ttk::button .tb.revert -text "読み直す" -command {loadFile $::curFile}
ttk::button .tb.new -text "複製して新規…" -command duplicate
ttk::checkbutton .tb.code -text "生成コード" -variable ::showCode -command modeChanged
ttk::checkbutton .tb.nl -text "改行を ⏎ で表示" -variable ::showNl -command redisplay
ttk::checkbutton .tb.stack -text "出力を縦に並べる" -variable ::stacked -command relayout
ttk::label .tb.al -text "  引数:"
ttk::entry .tb.args -textvariable ::args -width 24
pack .tb.run .tb.save .tb.revert .tb.new -side left -padx 2
pack .tb.code .tb.nl .tb.stack -side left -padx 8
pack .tb.al .tb.args -side left
pack .tb -side top -fill x

ttk::label .status -textvariable ::status -anchor w -padding 4
pack .status -side bottom -fill x

# ---- main panes ----
ttk::panedwindow .main -orient horizontal
pack .main -fill both -expand 1

ttk::frame .left
listbox .left.lb -width 38 -exportselection 0 -font TkFixedFont \
    -yscrollcommand {.left.sb set}
ttk::scrollbar .left.sb -command {.left.lb yview}
pack .left.sb -side right -fill y
pack .left.lb -fill both -expand 1
.main add .left -weight 0

ttk::panedwindow .right -orient vertical
.main add .right -weight 1

proc mktext {w args} {
    ttk::frame $w
    text $w.t -wrap none -font TkFixedFont -undo 1 \
        -xscrollcommand [list $w.x set] -yscrollcommand [list $w.y set] {*}$args
    ttk::scrollbar $w.x -orient horizontal -command [list $w.t xview]
    ttk::scrollbar $w.y -orient vertical -command [list $w.t yview]
    grid $w.t $w.y -sticky nsew
    grid $w.x -sticky ew
    grid columnconfigure $w 0 -weight 1
    grid rowconfigure $w 0 -weight 1
    return $w
}

ttk::labelframe .src -text "テンプレート" -padding 2
mktext .src.f -height 14
pack .src.f -fill both -expand 1
.right add .src -weight 1

proc ow {v} { return .out.p[string tolower $v] }

proc buildOut {} {
    catch {destroy .out}
    ttk::panedwindow .out -orient [expr {$::stacked ? "vertical" : "horizontal"}]
    foreach v $::variants {
        ttk::labelframe [ow $v] -padding 2
        ttk::label [ow $v].title -text $::desc($v)
        [ow $v] configure -labelwidget [ow $v].title
        mktext [ow $v].f -width 30 -height 8
        pack [ow $v].f -fill both -expand 1
        [ow $v].f.t tag configure nl -foreground gray60
        [ow $v].f.t tag configure eof -foreground gray60
        [ow $v].f.t tag configure err -foreground red3
        .out add [ow $v] -weight 1
    }
    .right add .out -weight 2
}
buildOut

# ---- actions ----
proc srcText {} { .src.f.t get 1.0 "end-1c" }

proc listFiles {} {
    .left.lb delete 0 end
    foreach f [lsort [glob -nocomplain -directory $::exDir *.yatt]] {
        .left.lb insert end [file tail $f]
    }
}

proc loadFile {file} {
    if {$file eq ""} return
    set fh [open $file r]
    fconfigure $fh -translation lf -encoding utf-8
    set text [read $fh]
    close $fh
    .src.f.t delete 1.0 end
    .src.f.t insert 1.0 $text
    .src.f.t edit reset
    .src.f.t edit modified 0
    set ::curFile $file
    .src configure -text "テンプレート: [file tail $file]"
    runAll
}

proc writeFile {file text} {
    set fh [open $file w]
    fconfigure $fh -translation lf -encoding utf-8
    puts -nonewline $fh $text
    close $fh
}

proc saveAndRun {} {
    if {$::curFile eq ""} return
    writeFile $::curFile [srcText]
    .src.f.t edit modified 0
    runAll
}

proc duplicate {} {
    if {$::curFile eq ""} return
    set f [tk_getSaveFile -initialdir $::exDir -defaultextension .yatt \
               -initialfile [file tail $::curFile] -title "新しい例の名前"]
    if {$f eq ""} return
    writeFile $f [srcText]
    listFiles
    set i [lsearch -exact [.left.lb get 0 end] [file tail $f]]
    if {$i >= 0} { .left.lb selection clear 0 end; .left.lb selection set $i; .left.lb see $i }
    loadFile $f
}

# 編集中の内容を一時ファイルに書いて、variant ごとに try.pl --raw を呼ぶ
proc runAll {} {
    if {$::curFile eq ""} return
    set tmpdir [expr {[info exists ::env(TMPDIR)] ? $::env(TMPDIR) : "/tmp"}]
    set tmp [file join $tmpdir newline-lab-[pid].yatt]
    writeFile $tmp [srcText]
    set t0 [clock milliseconds]
    foreach v $::variants {
        if {[info exists ::alsoLib($v)]} {
            set ::env(NEWLINE_LAB_LIB) $::alsoLib($v)
            set cmd [list perl $::tryPl --raw new]
        } else {
            unset -nocomplain ::env(NEWLINE_LAB_LIB)
            set cmd [list perl $::tryPl --raw $v]
        }
        if {$::showCode} { lappend cmd -s }
        lappend cmd $tmp
        if {[string trim $::args] ne ""} { lappend cmd -- {*}$::args }
        if {[catch {exec -keepnewline -- {*}$cmd 2>@1} out]} {
            set ::raw($v) "ERROR: $out"
        } else {
            set ::raw($v) $out
        }
    }
    unset -nocomplain ::env(NEWLINE_LAB_LIB)
    file delete $tmp
    redisplay
    set mod [expr {[.src.f.t edit modified] ? " (未保存の編集あり)" : ""}]
    set ::status "[file tail $::curFile]$mod  —  [expr {[clock milliseconds]-$t0}] ms  —  \
[expr {$::showCode ? {生成コード} : {出力}}]"
}

proc redisplay {} {
    foreach v $::variants {
        set t [ow $v].f.t
        $t configure -state normal
        $t delete 1.0 end
        if {![info exists ::raw($v)]} { $t configure -state disabled; continue }
        set text $::raw($v)
        set isErr [string match "ERROR:*" $text]
        if {$::showNl && !$::showCode && !$isErr} {
            set lines [split $text "\n"]
            set last [lindex $lines end]
            foreach line [lrange $lines 0 end-1] {
                $t insert end $line {} "⏎\n" nl
            }
            $t insert end $last {} "(EOF)" eof
        } else {
            $t insert end $text [expr {$isErr ? "err" : ""}]
        }
        $t configure -state disabled
        # 従来と違う pane は色を付ける
        set same [expr {$v eq "compat" || $::raw($v) eq $::raw(compat)}]
        $t configure -background [expr {$same ? "white" : "#fff3c4"}]
        set mark [expr {$v eq "compat" ? "" : $same ? "  — 従来と同じ" : "  — ★ 従来と違う"}]
        [ow $v].title configure -text "$::desc($v)$mark" \
            -foreground [expr {$same ? "black" : "#a04000"}]
    }
}

proc relayout {} {
    buildOut
    redisplay
}

proc modeChanged {} {
    # 生成コードは行が長いので、縦に並べた方が読みやすい
    if {$::showCode && !$::stacked} { set ::stacked 1; buildOut }
    runAll
}

bind .left.lb <<ListboxSelect>> {
    set sel [.left.lb curselection]
    if {$sel ne ""} { loadFile [file join $::exDir [.left.lb get [lindex $sel 0]]] }
}
bind . <Control-Return> {runAll; break}
bind .src.f.t <Control-Return> {runAll; break}
bind . <Control-s> {saveAndRun; break}
bind .src.f.t <Control-s> {saveAndRun; break}
bind .tb.args <Return> runAll

listFiles
if {[.left.lb size] > 0} {
    .left.lb selection set 0
    loadFile [file join $::exDir [.left.lb get 0]]
}

# 動作確認用: NEWLINE_LAB_SELFTEST=1 で全例を一巡して終了する
if {[info exists ::env(NEWLINE_LAB_SELFTEST)]} {
    update
    set n 0
    foreach name [.left.lb get 0 end] {
        loadFile [file join $::exDir $name]
        foreach v $::variants {
            if {[string match "ERROR:*" $::raw($v)]} { puts "ERROR in $name/$v: $::raw($v)" }
        }
        incr n
    }
    set ::showCode 1; modeChanged; update
    loadFile [file join $::exDir 13-mail-like.yatt]
    puts "selftest: 13 src has kanji: [string match "*様*" [srcText]], out has kanji: [string match "*様*" $::raw(compat)], src chars=[string length [srcText]]"
    puts "selftest: $n examples, code mode length compat=[string length $::raw(compat)]"
    set ::showCode 0; set ::stacked 0; relayout; runAll; update
    puts "selftest: ok"
    exit
}
