# Random Weird Things - Part Ⅴ

> Published at 2026-12-13T21:53:43+02:00

Every so often I stumble upon random, weird, and completely unexpected things on the internet. I thought it would be neat to share them here from time to time. This is the fifth run, just in time for the end of the year.

```
    /\_/\           /\_/\
   ( -.- )  zzz    ( o.o )  pet me!
    > ^ <           > ^ <
   /     \         /     \~~~~~~~~~~
  (_______)       (_______)    <- tail, stretched
```

<< template::inline::index random-weird-things

<< template::inline::toc

## 41. Pet the Cat

A Japanese website that is a cat petting simulator. That's it. You trace over the head or the back with your mouse and the cat gets petted. Drag outwards from the tail and the tail stretches, like, really far. Move back past the base of the tail and you're petting the back again. There is keyboard support too: space pets the back and `T` pets the tail. And if cats aren't your thing, there's a horse mode. I lost way too many minutes on this one.

=> ./random-weird-things-v/pet-the-cat.png Pet the cat screenshot
=> https://pet-the-cat.pages.dev/ 猫撫でシミュレーター (Cat petting simulator)

## 42. A 3D Shooter in COBOL

Someone looked at modern game engines and thought "this is too easy". So they wrote a first-person shooter in COBOL. From scratch. It has a grid-based Wolfenstein 3D style level and a sector/linedef map with doors and different floor heights, so it's basically DOOM-like. You need `cobc` (GnuCOBOL), `ffplay` and `bash`, and then WASD and space to shoot things. The README describes it as "an out-of-body experience in the ways of COBOL tomfoolery". Accurate.

=> ./random-weird-things-v/fps-cob.png FPS.cob screenshot
=> https://github.com/icitry/FPS.cob FPS.cob on GitHub
=> https://www.youtube.com/watch?v=qzpZQe7JT-o I Made a First-Person Shooter in COBOL From Scratch (YouTube)

Have a look at the other repos of the same author, too. There's an SQL game engine, HTML as a programming language, a quine game engine and Reddit disguised as Outlook. Never a dull moment.

## 43. curl Was Accidentally Turing-Complete

From curl 8.12 through 8.16, the config files could slice variable values and include other config files without any depth limit. Put those two features together and you can simulate a two-counter Minsky machine, which makes curl Turing-complete. For nine months. Counters are just strings of `x` characters, and the file names act as jump labels:

```
INC(R)        expand-variable = "r={{r}}x"
DEC(R)        expand-variable = "r[1-]={{r}}"
JZ(R, _, _x)  expand-variable = "t[0-0]={{r}}"
              expand-config = "state_{{t}}.conf"
JMP(S)        expand-config = "S.conf"
```

Somebody then of course implemented "99 Bottles of Beer on the Wall" in it. curl 8.17 added a five-level include cap, which ended the fun. The pull request doesn't mention Turing completeness at all. Coincidence? :-)

=> ./random-weird-things-v/curl-turing-complete.png The curl Turing-completeness write-up
=> https://seriot.ch/computation/curl.html How curl was accidentally Turing-complete for nine months

## 44. Destroy Any Website

You type in the address of any website and it gets turned into a destructible pixel-art level. Text, images and boxes all become blocks, and you fight your way through them. Solo or with friends, right in your browser. Very satisfying.

=> ./random-weird-things-v/destroy-any-website.png Destroy Any Website, Wikipedia already half destroyed
=> https://destroy.spritefusion.com/ Destroy Any Website

## 45. Snake in the URL bar

A snake game that runs entirely in your browser's address bar. The game field is drawn with Braille characters in the URL fragment, and you steer with the arrow keys. The score ends up in the URL too. Bookmarking a game state has never been easier.

=> ./random-weird-things-v/url-snake.gif URL Snake gameplay (GIF from the project's README)
=> https://demian.ferrei.ro/snake URL Snake!

## 46. A Website Stored in a Favicon

A favicon is just an image. An image is just pixels. Pixels are just bytes. So why not store a website in it? Tim Wehrle wrote the HTML bytes straight into the RGB channels (with a 4-byte length header in front). The whole thing fits into a 9x9 pixel PNG, which is smaller than a usual favicon! It looks like noise, but a tiny bit of JavaScript draws the favicon onto a canvas, reads back the pixels and renders the decoded HTML. Is it useful? No. Do I love it? Yes.

=> ./random-weird-things-v/website-in-favicon.png I Stored a Website in a Favicon
=> https://www.timwehrle.de/blog/i-stored-a-website-in-a-favicon/ I Stored a Website in a Favicon

## 47. Slap Your MacBook

`spank` uses the accelerometer in Apple Silicon MacBooks (it's there, who knew!) to detect when you slap your laptop. And then it yells back. "Ow!" in normal mode, Halo death sounds in `--halo` mode, and there's also a `--sexy` mode with escalating responses depending on how often you slap it. I'm not going to describe that one any further. Needs `sudo` and an M2 or newer.

```sh
sudo spank          # says "ow!" when slapped
sudo spank --halo   # plays Halo death sounds
```

=> ./random-weird-things-v/spank.png spank: laptop discipline
=> https://github.com/taigrr/spank spank

## 48. Windows 9x Subsystem for Linux

Microsoft has WSL, the Windows Subsystem for Linux. So someone wrote WSL9x, the Windows 9x Subsystem for Linux. It runs a modern Linux kernel (6.19!) side by side with Windows 95, no reboot required. It's a hacked user-mode Linux running in ring 0 and calling the Win9x kernel APIs, a VxD driver to bootstrap it all, and a tiny 16-bit DOS program, `wsl.com`, so you can use MS-DOS prompt windows as terminals. Syscalls go through the general protection fault handler, because Win9x's interrupt table is too short for `int 0x80`. Proudly written without AI, according to the README.

=> ./random-weird-things-v/wsl9x.png WSL9x running fastfetch on Windows 95
=> https://codeberg.org/hails/wsl9x WSL9x

## Silly programming languages

### 49. Tabloid

A Turing-complete programming language inspired by clickbait headlines. Variables are declared with `EXPERTS CLAIM`, functions with `DISCOVER HOW TO`, you print with `YOU WON'T WANT TO MISS`, `true` and `false` are `TOTALLY RIGHT` and `COMPLETELY WRONG`, and every program has to end with `PLEASE LIKE AND SUBSCRIBE`:

```
DISCOVER HOW TO factorial WITH n
RUMOR HAS IT
    WHAT IF n IS ACTUALLY 0
        SHOCKING DEVELOPMENT 1
    LIES!
        SHOCKING DEVELOPMENT
            n TIMES (factorial OF (n MINUS 1))
END OF STORY

EXPERTS CLAIM result TO BE factorial OF 10
YOU WON'T WANT TO MISS 'Result is'
YOU WON'T WANT TO MISS result

PLEASE LIKE AND SUBSCRIBE
```

=> ./random-weird-things-v/tabloid.jpg Tabloid website screenshot
=> https://tabloid.vercel.app/ Tabloid: the clickbait headline programming language

### 50. go2bf

Compile Go to Brainfuck! It handles `for` loops, if-else chains, modulo... enough for FizzBuzz, which turns into a wall of `>`, `<`, `+`, `-` and brackets. And `go2bf run` executes it right away.

```
$ go2bf fizzbuzz.go
>>>>>>>>+>>>>>>>>+>>>>>>>>+>>>>>>>>+[>>>>>>>>]>>>[>>>]+++[<+++++>-]<[>+<-[>>>+<<
<-]>>>]<<[<<<]<<<<<<<<[<<<<<<<<]>[-]>>>>>[-]>[-]<<<<<<[>>>>>+>+<<<<<<-]>>>>>>[<<
...
$ go2bf run fizzbuzz.go
1
2
Fizz
4
Buzz
...
```

=> ./random-weird-things-v/go2bf.png FizzBuzz compiled to Brainfuck with go2bf
=> https://github.com/itchyny/go2bf go2bf

Found something weird lately? Send me a link!

E-Mail your comments to `paul@nospam.buetow.org` :-)

=> ../ Back to the main site
