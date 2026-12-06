----------------------------- MODULE LinePages -----------------------------
(***************************************************************************)
(* The Line Diagram's pages, from LineDiagramPage in                       *)
(* Begiai/Features/LineDiagram/LineDiagramTab.swift.                       *)
(*                                                                         *)
(* A page for each line sits side by side in a horizontal scroll view.     *)
(* The chosen line (`chosenName`, kept in AppStorage), the page in view    *)
(* (`page`, the scroll position binding) and the scroll offset (`pos`)     *)
(* must agree once nothing moves, and no spine may draw a train past its   *)
(* line's last station, whatever order the rider's taps, swipes,           *)
(* VoiceOver adjusts, the once-a-second refresh and a new timetable come   *)
(* in.                                                                     *)
(*                                                                         *)
(* SwiftUI runs onChange handlers before it takes the next touch or tick,  *)
(* so a step that changes state first runs every handler it set off       *)
(* (Busy), in any order, and only then can a new event come.               *)
(***************************************************************************)
EXTENDS Integers, FiniteSets, Sequences

CONSTANTS
    \* The guards in the Swift code. The real code has each one TRUE; a
    \* config that sets one FALSE is a broken variant that must fail.
    GuardByRevision,  \* `current ? lines : []` and `current ? placed[line.id] ?? [] : []`
    SlideToChosen,    \* onChange(of: chosen.id) moves the page to the chosen line
    ChooseOnIdle      \* onScrollPhaseChange: when the pages come to rest, their line is chosen

\* Two timetables. A line's id is its index in its timetable, so the same id
\* can be another line, with fewer stations, in the next one.
MaxRev == 2
NamesOf(r) == IF r = 1 THEN <<"A", "B", "C">> ELSE <<"B", "A">>
StationsOf(r) == IF r = 1 THEN <<4, 3, 5>> ELSE <<2, 4>>
N(r) == IF r = 0 THEN 0 ELSE Len(NamesOf(r))
Ids(r) == 1..N(r)
Names == {"A", "B", "C"}

VARIABLES
    rev,          \* store.revision: the timetable in use
    workedOut,    \* `workedOut`: the timetable `lines` and `placed` come from (0 = nil)
    placed,       \* `placed`: line id -> the lowest row a train is drawn at (stations - 1, the worst case)
    chosenName,   \* `chosenName` (AppStorage)
    page,         \* `page`, bound to .scrollPosition(id:) (0 = nil)
    pos,          \* the page the scroll view shows (0 = no scroll view)
    phase,        \* the scroll phase: "idle", "dragging", "decelerating", "animating"
    target,       \* where an animated scroll is going
    dragFrom,     \* the page a drag started on: .viewAligned(limitBehavior: .always) moves one page a swipe
    seenChosen,   \* the chosen.id the onChange handler last saw (0 = no scroll view yet)
    needUpdate,   \* onChange(of: DiagramMoment) or onChange(of: chosenName) is due: update(at:)
    reduceMotion  \* Reduce Motion or VoiceOver on: a chosen line shows without the slide

vars == <<rev, workedOut, placed, chosenName, page, pos, phase, target, dragFrom,
          seenChosen, needUpdate, reduceMotion>>

Min(a, b) == IF a < b THEN a ELSE b
Max(a, b) == IF a > b THEN a ELSE b

\* `let current = workedOut == store.revision`
Current == workedOut = rev
\* `let lines = current ? lines : []`: the lines the page draws.
Lines == IF Current THEN Ids(rev) ELSE {}
IndexOf(r, name) == IF \E i \in Ids(r) : NamesOf(r)[i] = name
                    THEN CHOOSE i \in Ids(r) : NamesOf(r)[i] = name ELSE 0
\* `let chosen = lines.first { $0.name == chosenName } ?? lines.first`
Chosen == IF Lines = {} THEN 0
          ELSE IF IndexOf(rev, chosenName) # 0 THEN IndexOf(rev, chosenName) ELSE 1
\* `if let chosen, let engine = store.engine`: the scroll view shows only with a chosen line.
Shown == Chosen # 0

\* The pages drawn, each with its spine: with the guard, the lines of this
\* timetable; without it, whatever `lines` holds, which may be the last one's.
Drawn == IF GuardByRevision THEN Lines ELSE Ids(workedOut)
\* `trains: current ? placed[line.id] ?? [] : []`: a page's trains.
Trains(i) == IF GuardByRevision /\ ~Current THEN -1
             ELSE IF i \in DOMAIN placed THEN placed[i] ELSE -1

ChosenDue == IF Shown THEN seenChosen # Chosen ELSE seenChosen # 0
Busy == ChosenDue \/ needUpdate

TypeOK ==
    /\ rev \in 1..MaxRev
    /\ workedOut \in 0..MaxRev
    /\ chosenName \in Names \cup {""}
    /\ page \in 0..3 /\ pos \in 0..3 /\ target \in 0..3 /\ dragFrom \in 0..3 /\ seenChosen \in 0..3
    /\ phase \in {"idle", "dragging", "decelerating", "animating"}
    /\ needUpdate \in BOOLEAN /\ reduceMotion \in BOOLEAN

Init ==
    /\ rev = 1 /\ workedOut = 0 /\ placed = <<>>
    /\ chosenName \in Names \cup {""}
    /\ page = 0 /\ pos = 0 /\ phase = "idle" /\ target = 0 /\ dragFrom = 0
    /\ seenChosen = 0 /\ needUpdate = TRUE
    /\ reduceMotion \in BOOLEAN

(***************************************************************************)
(* Handlers                                                                *)
(***************************************************************************)

\* update(at:): the lines, and the trains of the chosen line
\* and the lines beside it, worked out for the timetable in use.
Update ==
    /\ needUpdate
    /\ LET idx == IF IndexOf(rev, chosenName) # 0 THEN IndexOf(rev, chosenName) ELSE 1
           window == Max(idx - 1, 1)..Min(idx + 1, N(rev))
       IN placed' = [i \in window |-> StationsOf(rev)[i] - 1]
    /\ workedOut' = rev
    /\ needUpdate' = FALSE
    /\ UNCHANGED <<rev, chosenName, page, pos, phase, target, dragFrom, seenChosen, reduceMotion>>

\* onScrollPhaseChange at .idle, shared by both ways the pages come to rest.
ChooseResting(p) ==
    IF ChooseOnIdle /\ p \in Lines /\ NamesOf(rev)[p] # chosenName
    THEN chosenName' = NamesOf(rev)[p] /\ needUpdate' = TRUE
    ELSE UNCHANGED <<chosenName, needUpdate>>

\* onChange(of: chosen.id, initial: true), and the scroll view coming and
\* going with `if let chosen`.
OnChosen ==
    /\ ChosenDue
    /\ IF ~Shown
       THEN /\ seenChosen' = 0 /\ pos' = 0 /\ phase' = "idle" /\ target' = 0
            /\ UNCHANGED <<page, dragFrom>>
       ELSE LET new == Chosen
                appear == seenChosen = 0
            IN /\ seenChosen' = new
               /\ IF ~SlideToChosen
                  THEN \* No handler: a new scroll view shows the bound page, or its first.
                       /\ pos' = IF appear THEN (IF page \in Lines THEN page ELSE 1) ELSE pos
                       /\ UNCHANGED <<page, phase, target, dragFrom>>
                  ELSE IF page = new
                  THEN /\ pos' = IF appear THEN new ELSE pos
                       /\ UNCHANGED <<page, phase, target, dragFrom>>
                  ELSE IF phase = "dragging"
                  THEN \* The finger holds the pages; only the binding moves.
                       /\ page' = new
                       /\ UNCHANGED <<pos, phase, target, dragFrom>>
                  ELSE IF appear \/ reduceMotion
                  THEN \* old == new, Reduce Motion or VoiceOver: no animation.
                       /\ page' = new /\ pos' = new /\ phase' = "idle"
                       /\ UNCHANGED <<target, dragFrom>>
                  ELSE /\ page' = new /\ phase' = "animating" /\ target' = new
                       /\ UNCHANGED <<pos, dragFrom>>
    /\ UNCHANGED <<rev, workedOut, placed, chosenName, needUpdate, reduceMotion>>

(***************************************************************************)
(* Events: the rider, the clock and the timetable                          *)
(***************************************************************************)

\* The TimelineView's second, or a star changed on the map's tab.
\* A tick comes once a second, never from a drawing: the code keys update(at:) on the
\* timeline's tick (context.date, from a fixed start), not on the clock's now, which
\* changed on each drawing and froze the app on 2026-12-06. The model leaves drawing out.
Tick ==
    /\ ~Busy
    /\ needUpdate' = TRUE
    /\ UNCHANGED <<rev, workedOut, placed, chosenName, page, pos, phase, target, dragFrom, seenChosen, reduceMotion>>

\* A new timetable: store.revision moves on.
NewTimetable ==
    /\ ~Busy
    /\ rev < MaxRev
    /\ rev' = rev + 1 /\ needUpdate' = TRUE
    /\ UNCHANGED <<workedOut, placed, chosenName, page, pos, phase, target, dragFrom, seenChosen, reduceMotion>>

\* LineChip's button, or VoiceOver's swipe up or down on the name (LineFacts):
\* both write `chosenName`, which sets off onChange(of: chosenName).
Choose(i) ==
    /\ i \in Lines
    /\ NamesOf(rev)[i] # chosenName
    /\ chosenName' = NamesOf(rev)[i] /\ needUpdate' = TRUE
    /\ UNCHANGED <<rev, workedOut, placed, page, pos, phase, target, dragFrom, seenChosen, reduceMotion>>

ChipTap == ~Busy /\ \E i \in Lines : Choose(i)
Adjust == ~Busy /\ Shown /\ \E d \in {-1, 1} : Choose(Chosen + d)

DragStart ==
    /\ ~Busy
    /\ Shown /\ pos \in Lines /\ phase \in {"idle", "animating"}
    /\ phase' = "dragging" /\ dragFrom' = pos
    /\ UNCHANGED <<rev, workedOut, placed, chosenName, page, pos, target, seenChosen, needUpdate, reduceMotion>>

\* The finger moves the pages, at most one page from where it started, and
\* the binding follows.
DragTo ==
    /\ ~Busy
    /\ phase = "dragging"
    /\ \E p \in Lines :
        /\ p >= dragFrom - 1 /\ p <= dragFrom + 1 /\ p # pos
        /\ pos' = p /\ page' = p
    /\ UNCHANGED <<rev, workedOut, placed, chosenName, phase, target, dragFrom, seenChosen, needUpdate, reduceMotion>>

DragEnd ==
    /\ ~Busy
    /\ phase = "dragging"
    /\ phase' = "decelerating"
    /\ UNCHANGED <<rev, workedOut, placed, chosenName, page, pos, target, dragFrom, seenChosen, needUpdate, reduceMotion>>

\* An animated scroll passes each page between; the binding may or may not
\* report each one on the way.
AnimStep ==
    /\ ~Busy
    /\ phase = "animating" /\ target \in Lines /\ pos # target
    /\ pos' = IF target > pos THEN pos + 1 ELSE pos - 1
    /\ page' \in {page, pos'}
    /\ UNCHANGED <<rev, workedOut, placed, chosenName, phase, target, dragFrom, seenChosen, needUpdate, reduceMotion>>

\* The pages come to rest on a page: the binding reports it, and the idle
\* handler runs.
Rest ==
    /\ ~Busy
    /\ \/ phase = "decelerating"
       \/ phase = "animating" /\ (pos = target \/ target \notin Lines)
    /\ pos \in Lines
    /\ phase' = "idle" /\ page' = pos
    /\ ChooseResting(pos)
    /\ UNCHANGED <<rev, workedOut, placed, pos, target, dragFrom, seenChosen, reduceMotion>>

\* Handlers run only while Busy (each is enabled only by what it handles),
\* and every event waits until nothing is Busy.
Next ==
    \/ Update \/ OnChosen
    \/ Tick \/ NewTimetable \/ ChipTap \/ Adjust
    \/ DragStart \/ DragTo \/ DragEnd \/ AnimStep \/ Rest

Spec == Init /\ [][Next]_vars

(***************************************************************************)
(* What must hold                                                          *)
(***************************************************************************)

\* No spine draws a train past its line's last station, and no page asks for
\* a line the timetable in use does not have. A break is an index out of
\* range in LineSpine: the crash of 2026-11-27.
TrainsFit ==
    \A i \in Drawn :
        /\ i <= N(rev)
        /\ Trains(i) < StationsOf(rev)[i]

\* Once nothing moves, the page in view and the chips' highlight (which
\* follows `pos`) show the chosen line.
Quiet == ~Busy /\ phase = "idle" /\ Shown
AtRest == Quiet => (page = Chosen /\ pos = Chosen)

\* Once nothing moves, the chosen line's trains are worked out.
ChosenHasTrains == Quiet => Chosen \in DOMAIN placed
=============================================================================
