import Foundation

/// Keyboard and mouse layouts by kind of game, and which kind a game is from its name. Pure, so
/// Tests/keyboard-map-tests compiles it alone.
///
/// Buttons are by place: `a` is the bottom one (Switch B), `b` the right one (Switch A), `x` the left, `y` the top.
enum StrataKeyProfiles {
    typealias Bit = StrataKeyboardMap.Bit
    struct Profile: Equatable, Identifiable {
        let id: String
        let title: String
        let keys: [String: Bit]
        /// "left", "right" and "middle" button.
        var mouse: [String: Bit] = ["left": .a, "right": .b]
        /// Moving the mouse moves the right stick.
        var aims = false
    }

    private static let walk: [String: Bit] = ["w": .moveUp, "s": .moveDown, "a": .moveLeft, "d": .moveRight,
        "upArrow": .up, "downArrow": .down, "leftArrow": .left, "rightArrow": .right, "escape": .menu, "returnOrEnter": .menu]
    private static func make(_ id: String, _ title: String, _ keys: [String: Bit], _ mouse: [String: Bit] = ["left": .a, "right": .b], aims: Bool = false) -> Profile {
        Profile(id: id, title: title, keys: walk.merging(keys) { $1 }, mouse: mouse, aims: aims)
    }

    static let all: [Profile] = [
        make("shooter", "Shooter", ["spacebar": .a, "leftShift": .l3, "leftControl": .b, "c": .b, "r": .x, "e": .x, "f": .y, "q": .l1, "g": .r1, "v": .r3, "tab": .options, "1": .left, "2": .right, "3": .up, "4": .down],
             ["left": .r2, "right": .l2, "middle": .r3], aims: true),
        make("action", "Action adventure", ["spacebar": .a, "leftShift": .r2, "leftControl": .b, "c": .b, "e": .y, "f": .x, "r": .r1, "q": .l1, "v": .r3, "z": .l3, "tab": .options, "1": .left, "2": .right, "3": .up, "4": .down],
             ["left": .x, "right": .l2, "middle": .r3], aims: true),
        make("souls", "Souls-like", ["spacebar": .b, "leftShift": .b, "f": .a, "e": .y, "r": .x, "q": .r3, "v": .l3, "c": .l2, "x": .r2, "tab": .options, "1": .up, "2": .left, "3": .right, "4": .down],
             ["left": .r1, "right": .l1, "middle": .r3], aims: true),
        make("sandbox", "Building and survival", ["spacebar": .a, "leftControl": .l3, "leftShift": .r3, "e": .y, "q": .b, "f": .x, "z": .l1, "x": .r1, "tab": .options],
             ["left": .r2, "right": .l2, "middle": .x], aims: true),
        make("platformer", "Platformer", ["spacebar": .a, "z": .a, "j": .a, "x": .x, "k": .x, "c": .b, "l": .b, "v": .y, "leftShift": .r2, "q": .l1, "e": .r1,
             "w": .up, "s": .down, "a": .left, "d": .right]),
        make("fighting", "Fighting", ["u": .x, "i": .y, "o": .r1, "j": .a, "k": .b, "l": .r2, "y": .l1, "h": .l2, "w": .up, "s": .down, "a": .left, "d": .right, "spacebar": .up]),
        make("racing", "Racing", ["w": .r2, "s": .l2, "upArrow": .r2, "downArrow": .l2, "a": .moveLeft, "d": .moveRight, "leftArrow": .moveLeft, "rightArrow": .moveRight,
             "spacebar": .a, "leftShift": .b, "n": .b, "e": .r1, "q": .l1, "c": .y, "r": .x, "tab": .options], ["left": .r2, "right": .l2]),
        make("sports", "Sports", ["spacebar": .r2, "leftShift": .r2, "j": .a, "k": .b, "l": .x, "i": .y, "q": .l1, "e": .r1, "z": .l2, "tab": .options,
             "upArrow": .lookUp, "downArrow": .lookDown, "leftArrow": .lookLeft, "rightArrow": .lookRight]),
        make("rpg", "Role-playing (turns)", ["returnOrEnter": .a, "spacebar": .a, "z": .a, "delete": .b, "x": .b, "c": .y, "v": .x, "tab": .y, "q": .l1, "e": .r1, "r": .r2, "f": .l2, "escape": .menu,
             "w": .up, "s": .down, "a": .left, "d": .right]),
        make("strategy", "Strategy and management", ["spacebar": .menu, "q": .l1, "e": .r1, "z": .l2, "x": .r2, "f": .x, "r": .y, "delete": .b, "tab": .options,
             "upArrow": .lookUp, "downArrow": .lookDown, "leftArrow": .lookLeft, "rightArrow": .lookRight], ["left": .a, "right": .b, "middle": .x], aims: true),
        // Nintendo's own games: confirm is the right button, jumping and running differ from other consoles.
        make("zelda", "Zelda (open world)", ["spacebar": .y, "leftShift": .a, "leftControl": .l3, "c": .l3, "e": .b, "f": .l2, "q": .l1, "r": .r2, "g": .r1, "v": .r3, "tab": .menu, "m": .options,
             "1": .left, "2": .right, "3": .up, "4": .down], ["left": .x, "right": .l2, "middle": .r3], aims: true),
        make("mario", "Mario-style", ["spacebar": .a, "k": .b, "leftShift": .x, "j": .x, "l": .y, "leftControl": .l2, "c": .l2, "e": .r1, "q": .l1, "r": .r2],
             ["left": .x, "right": .a], aims: true),
        make("pokemon", "Pokémon", ["spacebar": .b, "returnOrEnter": .b, "z": .b, "x": .a, "delete": .a, "c": .y, "v": .x, "leftShift": .a, "q": .l1, "e": .r1, "f": .l2, "r": .r2, "escape": .menu],
             ["left": .b, "right": .a], aims: true),
        make("switch", "Other Switch games", ["spacebar": .a, "e": .b, "returnOrEnter": .b, "f": .x, "r": .y, "q": .l1, "g": .r1, "leftShift": .l2, "c": .r2, "v": .r3, "z": .l3, "tab": .menu, "delete": .options, "escape": .menu],
             ["left": .x, "right": .l2, "middle": .r3], aims: true),
    ]
    static func profile(_ id: String) -> Profile? { all.first { $0.id == id } }

    /// Words in a game's name, by kind: well known series from 2000 on. A longer match wins over a shorter one.
    private static let series: [String: String] = [
        "shooter": "call of duty,modern warfare,black ops,warzone,battlefield,halo,counter strike,half life,portal,doom,quake,unreal tournament,far cry,crysis,bioshock,borderlands,destiny,overwatch,valorant,apex legends,fortnite,pubg,rainbow six,medal of honor,metro exodus,metro 2033,metro redux,stalker,titanfall,wolfenstein,left 4 dead,back 4 blood,payday,sniper elite,helldivers,warframe,paladins,team fortress,the finals,xdefiant,delta force,arena breakout,escape from tarkov,tarkov,hunt showdown,gears of war,gears 5,killzone,resistance,prey,deathloop,splatoon,ultrakill,turok,serious sam,timesplitters,perfect dark,goldeneye,operation flashpoint,arma,insurgency,squad,marvel rivals,the division,free fire,standoff,critical ops,modern combat,squadblast,blood strike,deep rock galactic,remnant,outriders,rage 2,mass effect,atomic heart,robocop,terminator resistance,dead island,dying light",
        "action": "grand theft auto,gta,red dead,assassin s creed,assassins creed,watch dogs,mafia,sleeping dogs,saints row,spider man,batman,arkham,god of war,devil may cry,bayonetta,metal gear,hitman,splinter cell,max payne,cyberpunk,witcher,skyrim,elder scrolls,oblivion,morrowind,fallout,starfield,dragon age,uncharted,tomb raider,the last of us,resident evil,biohazard,dead space,silent hill,horizon zero,horizon forbidden,ghost of tsushima,ghost of yotei,days gone,control,alan wake,death stranding,star wars,jedi,indiana jones,hogwarts,harry potter,just cause,prototype,infamous,yakuza,like a dragon,dynasty warriors,samurai warriors,hyrule warriors,kingdom hearts,final fantasy vii remake,final fantasy xv,final fantasy xvi,nier,genshin,honkai impact,wuthering waves,zenless,tower of fantasy,monster hunter,xenoblade,astral chain,warhammer,space marine,middle earth,shadow of mordor,shadow of war,avatar,scarface,godfather,bully,la noire,quantum break,sunset overdrive,ratchet,jak and daxter,sly cooper,stray,a plague tale,hellblade,kena,jedi survivor,dead by daylight,outlast,amnesia,the evil within,fatal frame,kunitsu,stellar blade,rise of the ronin,once human,ark survival",
        "souls": "dark souls,demon s souls,demons souls,elden ring,sekiro,bloodborne,nioh,lies of p,black myth,wukong,lords of the fallen,the surge,mortal shell,salt and sanctuary,code vein,khazan,wo long",
        "sandbox": "minecraft,terraria,roblox,rust,valheim,subnautica,no man s sky,the forest,sons of the forest,don t starve,dont starve,raft,grounded,palworld,enshrouded,dragon quest builders,trove,core keeper,7 days to die,conan exiles,green hell,astroneer,satisfactory,factorio",
        "platformer": "hollow knight,silksong,celeste,cuphead,ori and,hades,dead cells,rayman,sonic,crash bandicoot,spyro,mega man,castlevania,contra,metal slug,shovel knight,limbo,inside,little nightmares,it takes two,split fiction,fall guys,super meat boy,blasphemous,metroid,kirby,donkey kong,pikmin,luigi,yoshi,wario,astro bot,sackboy,little big planet,trine,braid,fez,spelunky,rogue legacy,enter the gungeon,binding of isaac,vampire survivors,geometry dash,lego,shantae,prince of persia,bloodstained,neon white,pizza tower,balatro",
        "fighting": "street fighter,tekken,mortal kombat,guilty gear,blazblue,dragon ball,naruto,injustice,soulcalibur,soul calibur,king of fighters,marvel vs,capcom vs,super smash,smash bros,dead or alive,virtua fighter,skullgirls,brawlhalla,melty blood,under night,granblue fantasy versus,fatal fury,samurai shodown,one piece pirate warriors,jojo,multiversus,2xko",
        "racing": "need for speed,forza,gran turismo,burnout,f1,formula 1,dirt,colin mcrae,asphalt,mario kart,crash team racing,trackmania,wreckfest,the crew,test drive,ridge racer,midnight club,project cars,assetto corsa,grid,wipeout,f zero,real racing,mxgp,motogp,ride,wrc,art of rally,hot wheels,kart,riptide,rocket league,trials,riders republic",
        "sports": "fifa,ea sports fc,fc 24,fc 25,fc 26,fc 27,pes,pro evolution,efootball,nba,nba 2k,madden,nhl,mlb,wwe,ufc,fight night,tony hawk,skate,tennis,golf,pga,football,soccer,basketball,baseball,cricket,rugby,volleyball,mario strikers,mario tennis,mario golf,nintendo switch sports,wii sports,olympics,snowboard,ssx,steep",
        "rpg": "final fantasy,dragon quest,persona,shin megami,tales of,octopath,triangle strategy,bravely,chrono,trails of,trails in,atelier,disgaea,ni no kuni,sea of stars,chained echoes,undertale,deltarune,omori,earthbound,paper mario,mario and luigi,yo kai,digimon,baldur s gate,baldurs gate,divinity original,pillars of eternity,metaphor,clair obscur,expedition 33,honkai star rail,epic seven,fire emblem,unicorn overlord,child of light,south park,darkest dungeon,slay the spire,monster sanctuary,cassette beasts,ys,rune factory,story of seasons,harvest moon,stardew,animal crossing,ace attorney,danganronpa,zero escape,professor layton,phoenix wright,steins gate",
        "strategy": "civilization,age of empires,age of mythology,starcraft,warcraft,command and conquer,command conquer,total war,xcom,cities skylines,simcity,the sims,rollercoaster tycoon,planet coaster,planet zoo,two point,football manager,league of legends,dota,hearthstone,company of heroes,crusader kings,europa universalis,stellaris,hearts of iron,anno,tropico,frostpunk,rimworld,into the breach,advance wars,wargroove,plants vs zombies,clash,teamfight,into the radius,diablo,path of exile,torchlight,lost ark,last epoch,grim dawn,world of warcraft,guild wars",
        "zelda": "breath of the wild,tears of the kingdom,zelda,link s awakening,links awakening,skyward sword,echoes of wisdom,immortals fenyx",
        "mario": "super mario,mario odyssey,mario 3d,bowser s fury,mario bros,mario wonder",
        "pokemon": "pokemon",
    ]
    static func words(_ name: String) -> String {
        let plain = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        return " " + plain.map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined().split(separator: " ").joined(separator: " ") + " "
    }
    /// The kind of game, from its name. Nil when it isn't a known one.
    static func detect(_ name: String) -> (profile: Profile, match: String)? {
        let title = words(name)
        var best: (id: String, match: String)?
        for (id, list) in series {
            for word in list.split(separator: ",").map(String.init) where title.contains(" " + word + " ") || (word.count > 4 && title.contains(" " + word)) {
                if best == nil || word.count > best!.match.count || (word.count == best!.match.count && id < best!.id) { best = (id, word) }
            }
        }
        return best.flatMap { found in profile(found.id).map { (profile: $0, match: found.match) } }
    }
}
