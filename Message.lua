local Class = require("lua.core.class")

---A message for the user, from the catalog `Message.TEXTS`: its key, and the values of its places, e.g. `{train = "ROJ1"}`. A value may be
---another message, e.g. a reason, or a list of values (see `Message.list()`), which are rendered in the same language. The server writes
---the messages to its log in English (`tostring()`), and tells the client them in Polish (see `Communication:notify()`).
---@class Message : Class
---@overload fun(key: string, values: table<string, any>?): Message
local Message = Class:derive("Message")

---The key of a list of values, see `Message.list()`.
local LIST = "_list"

---The texts of the messages, by their keys: in English (`en`) and in Polish (`pl`), with `{name}` for the value of the place `name`.
---@type table<string, {en: string, pl: string}>
Message.TEXTS = {
	[LIST] = {en = "", pl = ""},

	-- Dispatching the trains.
	["train.cannotGoOn"] = {
		en = "Train {train} cannot go on from {schematic}, as {problem}: {where}",
		pl = "Pociąg {train} nie może jechać dalej z {schematic}: {problem}; {where}",
	},
	["parking.staysWhereItIs"] = {en = "it stays where it is", pl = "zostaje, gdzie stoi"},
	["parking.waitsOnTrack"] = {en = "it waits on track {track}", pl = "czeka na torze {track}"},
	["parking.waitsAtPlatform"] = {
		en = "it waits on track {track}, at platform {platform}, as no side track without one is free",
		pl = "czeka na torze {track} przy peronie {platform}, bo żaden tor boczny bez peronu nie jest wolny",
	},
	["parking.noSideTrack"] = {en = "no side track is free, it waits at {place}", pl = "żaden tor boczny nie jest wolny, czeka na {place}"},
	["plan.runAroundNeeded"] = {
		en = "it has to change direction here: its locomotive can be run around it (`ob {track}`)",
		pl = "musi tu zmienić kierunek: lokomotywa może go objechać (`ob {track}`)",
	},
	["plan.finalNotOnMap"] = {
		en = "neither its final station {station} nor an end of the scenery towards it is on the map",
		pl = "na mapie nie ma ani jego stacji końcowej {station}, ani końca scenerii w jej stronę",
	},
	["plan.noWayToSceneryEnd"] = {
		en = "its way to the end of the scenery on {schematic} cannot be found (an exit on the way may have no track ID)",
		pl = "nie znaleziono drogi do końca scenerii na {schematic} (wyjazd po drodze może nie mieć ID toru)",
	},
	["plan.noWayOut"] = {en = "its way out of this schematic cannot be found", pl = "nie znaleziono drogi wyjazdu z tego schematu"},
	["plan.exitUnreachable"] = {en = "exit {exit} cannot be reached", pl = "nie da się dojechać do wyjazdu {exit}"},
	["plan.finalTrackUnreachable"] = {
		en = "no track of its final station {station} can be reached",
		pl = "nie da się dojechać do żadnego toru jego stacji końcowej {station}",
	},
	["plan.noTrackID"] = {en = "{place} has no track ID", pl = "{place} nie ma ID toru"},
	["train.waitsInFront"] = {
		en = "Train {train} waits in front of {station} to let {other} pass",
		pl = "Pociąg {train} czeka przed stacją {station}, przepuszczając {other}",
	},
	["train.waitsOnTrack"] = {
		en = "Train {train} waits on track {track} of {station} to let {other} pass",
		pl = "Pociąg {train} czeka na torze {track} stacji {station}, przepuszczając {other}",
	},
	["train.noSideTrackToWait"] = {
		en = "Train {train} does not wait for {other} at {station}: no side track is free",
		pl = "Pociąg {train} nie czeka na {other} na stacji {station}: żaden tor boczny nie jest wolny",
	},
	["train.otherLate"] = {
		en = "Train {train} does not wait for {other} any longer: it is late",
		pl = "Pociąg {train} nie czeka już na {other}: jest opóźniony",
	},
	["train.waitsToo"] = {
		en = "Train {train} waits at {station} to let {other} pass too",
		pl = "Pociąg {train} czeka na stacji {station}, przepuszczając również {other}",
	},
	["train.fitsNowhere"] = {
		en = "Train {train} ({length} m) fits on no track of {station}, and stops on track {track} ({trackLength} m)",
		pl = "Pociąg {train} ({length} m) nie mieści się na żadnym torze stacji {station} i staje na torze {track} ({trackLength} m)",
	},
	["train.doesNotFit"] = {
		en = "Train {train} ({length} m) does not fit on track {planned} of {station} ({trackLength} m), and goes to track {track}",
		pl = "Pociąg {train} ({length} m) nie mieści się na torze {planned} stacji {station} ({trackLength} m) i jedzie na tor {track}",
	},
	["train.passedStart"] = {
		en = "Train {train} has passed semaphore {semaphore} already, so the route from it is not set",
		pl = "Pociąg {train} minął już semafor {semaphore}, więc przebieg z niego nie jest ustawiany",
	},
	["route.substituteRelit"] = {
		en = "The substitute signal of {semaphore} has gone out before train {train} has passed it: it is lit again",
		pl = "Sygnał zastępczy na {semaphore} zgasł, zanim minął go pociąg {train}: zostaje zapalony ponownie",
	},
	["route.cut"] = {
		en = "The route of train {train} from {semaphore} has been cut, as another train has entered {track}: it is set again once its way is free",
		pl = "Przebieg pociągu {train} z {semaphore} został przerwany, bo inny pociąg wjechał na {track}: zostanie ustawiony ponownie, gdy droga będzie wolna",
	},
	["route.taken"] = {
		en = "Train {other} has taken the route from {semaphore} set for train {train}: it is set again for {train} once its way is free",
		pl = "Pociąg {other} zajął przebieg z {semaphore} ustawiony dla pociągu {train}: zostanie ustawiony ponownie dla {train}, gdy droga będzie wolna",
	},
	["train.alternativeTrack"] = {
		en = "Train {train}: track {planned} of station {station} is taken, the train goes to track {track} instead",
		pl = "Pociąg {train}: tor {planned} stacji {station} jest zajęty, pociąg jedzie na tor {track}",
	},
	["train.cameOntoOtherTrack"] = {
		en = "Train {train} has come onto track {track} of station {station} instead of track {planned}, it departs from there",
		pl = "Pociąg {train} wjechał na tor {track} stacji {station} zamiast na tor {planned} i stamtąd odjedzie",
	},
	["train.removedRoutesLeft"] = {
		en = "Train {train} removed ({reason}), routes may still be set at: {semaphores}. Cancel them with `su <semaphore>` if needed.",
		pl = "Pociąg {train} usunięty ({reason}), przebiegi mogą być nadal ustawione z: {semaphores}. W razie potrzeby odwołaj je przez `su <semafor>`.",
	},
	["removal.noTimetable"] = {en = "its timetable does not exist", pl = "jego rozkład nie istnieje"},
	["removal.reissued"] = {en = "its timetable has been issued again", pl = "jego rozkład wydano ponownie"},
	["removal.finished"] = {en = "its timetable is finished", pl = "jego rozkład się zakończył"},
	["removal.leftScenery"] = {en = "it has left the scenery through exit {exit}", pl = "opuścił scenerię wyjazdem {exit}"},
	["removal.leftSchematic"] = {en = "it has left the schematic", pl = "opuścił schemat"},
	["removal.notApproaching"] = {en = "it is no longer approaching exit {exit}", pl = "nie zbliża się już do wyjazdu {exit}"},

	-- The trains standing the wrong way, and their direction.
	["train.wrongWayNoCab"] = {
		en = "Train {train} stands the wrong way, and no driver's cab leads it the other way: turn it by hand",
		pl = "Pociąg {train} stoi odwrotnie, a żadna kabina nie prowadzi go w drugą stronę: obróć go ręcznie",
	},
	["train.wrongWayCabChange"] = {
		en = "Train {train} stands the wrong way: its driver changes the cab",
		pl = "Pociąg {train} stoi odwrotnie: maszynista zmienia kabinę",
	},
	["train.wrongWayCannotTell"] = {
		en = "Train {train} stands the wrong way, but its driver cannot be told to change the cab: {problem}",
		pl = "Pociąg {train} stoi odwrotnie, ale maszynisty nie da się poprosić o zmianę kabiny: {problem}",
	},
	["tracker.directionUnknown"] = {
		en = "Train {train}: its direction cannot be told, as no isolated circuit of the server is found past its ends; check that it goes the right way",
		pl = "Pociąg {train}: nie da się ustalić jego kierunku, bo za jego końcami nie ma obwodu izolowanego znanego serwerowi; sprawdź, czy jedzie we właściwą stronę",
	},

	-- The drivers of the trains on a track.
	["track.noDriverOf"] = {en = "train {train} has no driver on track {track}", pl = "pociąg {train} nie ma maszynisty na torze {track}"},
	["track.noDriver"] = {en = "there is no train with a driver on track {track}", pl = "na torze {track} nie ma pociągu z maszynistą"},
	["track.manyDrivers"] = {
		en = "there are {count} trains with a driver on track {track} ({trains}): give the command on a track where only one of them is",
		pl = "na torze {track} jest {count} pociągów z maszynistą ({trains}): wydaj polecenie na torze, na którym jest tylko jeden z nich",
	},
	["track.trainWithoutTimetable"] = {en = "a train without a timetable", pl = "pociąg bez rozkładu"},

	-- The routes.
	["schematic.reloaded"] = {en = "{schematic}: Schematic reloaded!", pl = "{schematic}: schemat wczytany ponownie"},
	["route.setUpTo"] = {en = "Route from {from} to {to} set only up to {upTo}: {reason}", pl = "Przebieg z {from} do {to} ustawiono tylko do {upTo}: {reason}"},
	["route.notSet"] = {en = "Route from {from} to {to} not set: {reason}", pl = "Nie ustawiono przebiegu z {from} do {to}: {reason}"},
	["route.obstacles"] = {en = "{count} obstacles, shown on the schematic", pl = "przeszkody ({count}) zaznaczone na schemacie"},
	["route.wayTaken"] = {en = "its way is taken", pl = "droga jest zajęta"},
	["itinerary.reserved"] = {en = "track {track} is reserved", pl = "tor {track} jest zarezerwowany"},
	["itinerary.reservedBy"] = {en = "track {track} is reserved by the route from {semaphore}", pl = "tor {track} jest zarezerwowany przez przebieg z {semaphore}"},
	["itinerary.occupied"] = {en = "track {track} is occupied", pl = "tor {track} jest zajęty"},
	["itinerary.occupiedBy"] = {en = "track {track} is occupied by {train}", pl = "tor {track} jest zajęty przez {train}"},
	["itinerary.switchForced"] = {en = "switch {switch} is forced", pl = "zwrotnica {switch} jest zablokowana"},
	["itinerary.switchTrackNotClear"] = {
		en = "switch {switch} cannot be thrown, as track {track} is not clear",
		pl = "zwrotnicy {switch} nie można przełożyć, bo tor {track} nie jest wolny",
	},
	["itinerary.semaphoreNotStop"] = {en = "semaphore {semaphore} does not show a stop signal", pl = "semafor {semaphore} nie pokazuje sygnału „stój”"},
	["itinerary.blockadeClosed"] = {en = "the track of blockade {blockade} is closed", pl = "tor blokady {blockade} jest zamknięty"},
	["itinerary.blockadeOtherWay"] = {en = "blockade {blockade} is set the other way", pl = "blokada {blockade} jest ustawiona w drugą stronę"},

	-- The line tracks closed.
	["blockade.cannotClose"] = {en = "The track of blockade {blockade} cannot be closed: {problem}", pl = "Nie można zamknąć toru blokady {blockade}: {problem}"},
	["blockade.trainOnIt"] = {en = "a train is on it", pl = "jest na nim pociąg"},
	["blockade.routeOntoIt"] = {en = "a route has been set onto it, to {track}", pl = "ustawiono na niego przebieg, do {track}"},
	["blockade.closed"] = {en = "The track of blockade {blockade} is closed", pl = "Tor blokady {blockade} jest zamknięty"},
	["blockade.opened"] = {en = "The track of blockade {blockade} is open", pl = "Tor blokady {blockade} jest otwarty"},
	["blockade.notClosedToAdmit"] = {
		en = "Train {train} is not admitted onto the track of blockade {blockade}: the track is not closed",
		pl = "Pociąg {train} nie został dopuszczony na tor blokady {blockade}: tor nie jest zamknięty",
	},
	["blockade.admitted"] = {
		en = "Train {train} is admitted onto the closed track of blockade {blockade}",
		pl = "Pociąg {train} został dopuszczony na zamknięty tor blokady {blockade}",
	},
	["blockade.notAdmitted"] = {
		en = "Train {train} is no longer admitted onto the closed track of blockade {blockade}",
		pl = "Pociąg {train} nie jest już dopuszczony na zamknięty tor blokady {blockade}",
	},
	["blockade.left"] = {
		en = "Train {train} has left the closed track of blockade {blockade}, and is no longer admitted onto it",
		pl = "Pociąg {train} zjechał z zamkniętego toru blokady {blockade} i nie jest już na niego dopuszczony",
	},

	-- The run-arounds of the locomotives.
	["runAround.notStartedOn"] = {en = "Run-around on {track} not started: {problem}", pl = "Nie rozpoczęto objazdu na {track}: {problem}"},
	["runAround.notStarted"] = {en = "Run-around of {train} on {track} not started: {problem}", pl = "Nie rozpoczęto objazdu pociągu {train} na {track}: {problem}"},
	["runAround.noTrain"] = {en = "there is no train with a timetable", pl = "nie ma pociągu z rozkładem"},
	["runAround.manyTrains"] = {
		en = "there are {count} trains on the track ({trains}): give the command on a track where only one of them is",
		pl = "na torze jest {count} pociągów ({trains}): wydaj polecenie na torze, na którym jest tylko jeden z nich",
	},
	["runAround.inProgress"] = {en = "it is in progress already", pl = "objazd już trwa"},
	["runAround.noShuntTarget"] = {en = "the track has no shunting target on any schematic", pl = "tor nie ma celu manewrów na żadnym schemacie"},
	["runAround.notInTimetable"] = {
		en = "the timetable of the train has no run-around (`runAround`) at its current station",
		pl = "rozkład pociągu nie ma objazdu (`runAround`) na bieżącej stacji",
	},
	["runAround.noStop"] = {en = "the train has no stop at its current station", pl = "pociąg nie ma postoju na bieżącej stacji"},
	["runAround.directionUnknown"] = {en = "the direction of the train is not known", pl = "kierunek pociągu nie jest znany"},
	["runAround.noTarget"] = {en = "the track of the train has no shunting target", pl = "tor pociągu nie ma celu manewrów"},
	["runAround.noSemaphore"] = {en = "there is no semaphore in front of the locomotive", pl = "przed lokomotywą nie ma semafora"},
	["runAround.noWay"] = {en = "no free way around the train", pl = "nie ma wolnej drogi wokół pociągu"},
	["runAround.stopped"] = {en = "Run-around of {train} on {track} stopped", pl = "Przerwano objazd pociągu {train} na {track}"},
	["runAround.message"] = {en = "Run-around of {train} on {track}: {text}", pl = "Objazd pociągu {train} na {track}: {text}"},
	["runAround.planned"] = {en = "planned through {first} and {second}", pl = "zaplanowany przez {first} i {second}"},
	["runAround.started"] = {en = "started, going through {first} and {second}", pl = "rozpoczęty, przez {first} i {second}"},
	["runAround.done"] = {en = "done, the locomotive is at the other end of the train", pl = "zakończony, lokomotywa jest na drugim końcu pociągu"},
	["runAround.cannotSend"] = {en = "stopped, as `{command}` cannot be sent: {problem}", pl = "przerwany, bo nie można wysłać `{command}`: {problem}"},
	["runAround.move"] = {en = "move {move} of {moves}: to {target}", pl = "ruch {move} z {moves}: do {target}"},

	-- The return timetables.
	["return.none"] = {en = "Train {train} gets no return timetable: {problem}", pl = "Pociąg {train} nie dostaje rozkładu powrotnego: {problem}"},
	["return.noNumber"] = {
		en = "its number has no digits to pair, give the number in `return`",
		pl = "jego numer nie ma cyfr do sparowania, podaj numer w `return`",
	},
	["return.noDriver"] = {en = "its driver is not found", pl = "nie znaleziono maszynisty"},
	["return.noTrack"] = {en = "the track it stands on is not known", pl = "nie wiadomo, na którym torze stoi"},
	["return.goesBack"] = {en = "Train {train} goes back as {number} at {time}", pl = "Pociąg {train} wraca jako {number} o {time}"},
	["return.notTaken"] = {
		en = "Train {train} gets no return timetable: the simulator has not taken it ({reason})",
		pl = "Pociąg {train} nie dostaje rozkładu powrotnego: symulator go nie przyjął ({reason})",
	},

	-- The commands of the client.
	["route.noTrainRoute"] = {en = "No train route leads from {from} to {to}", pl = "Żaden przebieg pociągowy nie prowadzi z {from} do {to}"},
	["route.noShuntRoute"] = {en = "No shunting route leads from {from} to {to}", pl = "Żaden przebieg manewrowy nie prowadzi z {from} do {to}"},
	["command.switchForced"] = {
		en = "Switch {switch} is forced. Unforce it with `ju {switch}` first.",
		pl = "Zwrotnica {switch} jest zablokowana. Najpierw odblokuj ją przez `ju {switch}`.",
	},
	["command.notSent"] = {en = "Command `{command}` not sent: {problem}", pl = "Nie wysłano polecenia `{command}`: {problem}"},
	["command.noTimetable"] = {en = "No timetable found! :(", pl = "Nie znaleziono rozkładu"},
	["command.timetable"] = {en = "Timetable: {name}", pl = "Rozkład: {name}"},
	["command.timetables"] = {en = "Timetables: {names}", pl = "Rozkłady: {names}"},
	["command.seed"] = {en = "Random seed: {seed}", pl = "Ziarno losowania: {seed}"},
	["command.timetableNotGiven"] = {en = "Timetable {train} not given: {problem}", pl = "Nie nadano rozkładu {train}: {problem}"},

	-- The circulations of the trains, from the file of the timetables.
	["circulations.loaded"] = {
		en = "Timetables loaded: {timetables} timetables in {circulations} circulations",
		pl = "Wczytano rozkłady: {timetables} rozkładów w {circulations} obiegach",
	},
	["circulations.badFile"] = {en = "The timetables file {file} cannot be read: {problem}", pl = "Nie można odczytać pliku rozkładów {file}: {problem}"},
	["circulations.problem"] = {en = "Circulation {circulation}: {problem}", pl = "Obieg {circulation}: {problem}"},
	["circulations.badStart"] = {en = "Timetable {train} has no valid start time", pl = "Rozkład {train} nie ma poprawnej godziny startu"},
	["circulations.noStations"] = {en = "Timetable {train} has fewer than two stations", pl = "Rozkład {train} ma mniej niż dwie stacje"},
	["circulations.notOnMap"] = {
		en = "Timetable {train}: neither its final station {station} nor an end of the scenery towards it is on the map",
		pl = "Rozkład {train}: na mapie nie ma ani jego stacji końcowej {station}, ani końca scenerii w jej stronę",
	},
	["circulations.idTwice"] = {en = "its ID is used twice", pl = "jego identyfikator jest użyty dwa razy"},
	["circulations.noTimetables"] = {en = "it has no timetables", pl = "nie ma rozkładów"},
	["circulations.unknownTimetable"] = {en = "timetable {train} is not in the file", pl = "rozkładu {train} nie ma w pliku"},
	["circulations.timetableTwice"] = {en = "timetable {train} is in circulation {other} too", pl = "rozkład {train} jest też w obiegu {other}"},
	["circulations.notContinuous"] = {
		en = "timetable {next} starts at {station}, not at {previousEnd}, where {previous} ends",
		pl = "rozkład {next} zaczyna się na stacji {station}, a nie {previousEnd}, gdzie kończy się {previous}",
	},
	["circulations.shortLayover"] = {
		en = "the layover between {previous} and {next} at {station} lasts {minutes} min, shorter than a cab change ({needed} min)",
		pl = "postój między {previous} a {next} na stacji {station} trwa {minutes} min, krócej niż zmiana kabiny ({needed} min)",
	},
	["circulations.noStart"] = {en = "it has no start: give `track` or `sceneryEnd`", pl = "nie ma początku: podaj `track` albo `sceneryEnd`"},
	["circulations.unknownTrack"] = {en = "track {track} of its start does not exist", pl = "toru {track} z jego początku nie ma"},
	["circulations.unknownSceneryEnd"] = {
		en = "{end} of its start is not an end of the scenery letting the trains in",
		pl = "{end} z jego początku nie jest końcem scenerii wpuszczającym pociągi",
	},
	["circulations.noTrainset"] = {
		en = "its start through an end of the scenery needs a trainset (`trainset`)",
		pl = "początek końcem scenerii wymaga składu (`trainset`)",
	},
	["circulations.badTrainset"] = {
		en = "its trainset must start with `trainset` and end with `endtrainset`",
		pl = "jego skład musi zaczynać się od `trainset` i kończyć na `endtrainset`",
	},
	["circulations.noTrainOnTrack"] = {en = "no train with a driver has come onto track {track} of its start", pl = "na tor {track} z jego początku nie wjechał żaden pociąg z maszynistą"},
	["circulations.started"] = {en = "Circulation {circulation} starts with {train} at {time}", pl = "Obieg {circulation} zaczyna się od {train} o {time}"},
	["return.goesOn"] = {en = "Train {train} goes on as {number} at {time}", pl = "Pociąg {train} jedzie dalej jako {number} o {time}"},

	-- The trains coming in through the ends of the scenery.
	["entry.notPlanned"] = {en = "Entry not planned: {problem}", pl = "Nie zaplanowano wjazdu: {problem}"},
	["entry.notPlannedOf"] = {en = "Entry of {train} not planned: {problem}", pl = "Nie zaplanowano wjazdu pociągu {train}: {problem}"},
	["entry.trainsetMissing"] = {
		en = "Entry of {train} not planned: its trainset must come right after the command `spe`",
		pl = "Nie zaplanowano wjazdu pociągu {train}: jego skład musi przyjść zaraz po poleceniu `spe`",
	},
	["entry.planned"] = {
		en = "Train {train} comes in through end of the scenery {exit} of {schematic} at {time}",
		pl = "Pociąg {train} wjedzie końcem scenerii {exit} na {schematic} o {time}",
	},
	["entry.nonePlanned"] = {en = "No trains are planned to come in", pl = "Nie zaplanowano żadnych wjazdów"},
	["entry.line"] = {en = "{train}: {schematic} {exit} at {time} ({state})", pl = "{train}: {schematic} {exit} o {time} ({state})"},
	["entry.state.trainset"] = {en = "waits for its trainset", pl = "czeka na skład"},
	["entry.state.planned"] = {en = "planned", pl = "zaplanowany"},
	["entry.state.spawned"] = {en = "put on the tracks", pl = "postawiony na torach"},
	["entry.notSceneryEnd"] = {en = "{exit} is not an end of the scenery on schematic {schematic}", pl = "{exit} nie jest końcem scenerii na schemacie {schematic}"},
	["entry.noTrainIn"] = {
		en = "end of the scenery {exit} on schematic {schematic} lets no train in",
		pl = "koniec scenerii {exit} na schemacie {schematic} nie wpuszcza pociągów",
	},
	["entry.noTrackID"] = {
		en = "end of the scenery {exit} on schematic {schematic} has no track ID, so a train put behind it would not be seen",
		pl = "koniec scenerii {exit} na schemacie {schematic} nie ma ID toru, więc pociąg postawiony za nim nie byłby widoczny",
	},
	["entry.noSpawnTrack"] = {
		en = "end of the scenery {exit} on schematic {schematic} has no track to put the trains on",
		pl = "koniec scenerii {exit} na schemacie {schematic} nie ma toru do stawiania pociągów",
	},
	["entry.alreadySpawned"] = {en = "train {train} has been put on the tracks already", pl = "pociąg {train} już postawiono na torach"},
	["entry.noPending"] = {en = "no entry waits for its trainset", pl = "żaden wjazd nie czeka na skład"},
	["entry.badTrainset"] = {
		en = "the trainset must start with `trainset <name> <track> <offset> <velocity>` and end with `endtrainset`",
		pl = "skład musi zaczynać się od `trainset <nazwa> <tor> <przesunięcie> <prędkość>` i kończyć na `endtrainset`",
	},
	["entry.noVehicles"] = {en = "the trainset has no vehicles", pl = "skład nie ma pojazdów"},
	["entry.cameIn"] = {
		en = "Train {train} has come in through end of the scenery {exit} of {schematic}",
		pl = "Pociąg {train} wjechał końcem scenerii {exit} na {schematic}",
	},
	["entry.timetableNotTaken"] = {
		en = "Train {train} has come in through end of the scenery {exit} of {schematic}, but its timetable has not been taken: {problem}",
		pl = "Pociąg {train} wjechał końcem scenerii {exit} na {schematic}, ale nie przyjął rozkładu: {problem}",
	},
	["entry.driverNotOnTrack"] = {
		en = "Train {train} has been put on track {spawn}, but its driver has not come onto track {track} of end of the scenery {exit} of {schematic}: put the trains on a track within its isolated circuit",
		pl = "Pociąg {train} postawiono na torze {spawn}, ale jego maszynista nie znalazł się na torze {track} końca scenerii {exit} na {schematic}: stawiaj pociągi na torze w obrębie jego obwodu izolowanego",
	},
}

---Creates a message.
---@param key string The key of the message, see `Message.TEXTS`.
---@param values table<string, any>? The values of its places.
function Message:new(key, values)
	assert(Message.TEXTS[key], "Unknown message: " .. tostring(key))
	self.key = key
	self.values = values or {}
end

---Returns a list of the given values, each rendered in the language of the message it is in, joined by the given separator.
---@param items any[] The values.
---@param separator string? The separator, `", "` by default.
---@return Message
function Message.list(items, separator)
	return Message(LIST, {items = items, separator = separator or ", "})
end

---Returns the text of the given value in the given language: a message rendered (see `Message:render()`), or anything else as it is,
---e.g. a reason given by the simulator, which is the same in each language.
---@param value any The value.
---@param language "en"|"pl" The language.
---@return string
function Message.toText(value, language)
	if getmetatable(value) == Message then
		return value:render(language)
	end
	return tostring(value)
end

---Returns the text of this message in the given language, with the values in its places. A place without a value stays as it is.
---@param language "en"|"pl" The language.
---@return string
function Message:render(language)
	if self.key == LIST then
		local texts = {}
		for i, item in ipairs(self.values.items) do
			texts[i] = Message.toText(item, language)
		end
		return table.concat(texts, self.values.separator)
	end
	local template = Message.TEXTS[self.key][language] or Message.TEXTS[self.key].en
	local text = template:gsub("{(%w+)}", function(name)
		local value = self.values[name]
		if value == nil then
			return "{" .. name .. "}"
		end
		return Message.toText(value, language)
	end)
	return text
end

---Returns the text of this message in English, e.g. for the log.
---@return string
function Message:__tostring()
	return self:render("en")
end

---Joins a message with a text, in English, as `tostring()` does.
---@param a any
---@param b any
---@return string
function Message.__concat(a, b)
	return tostring(a) .. tostring(b)
end

return Message
