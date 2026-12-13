# Random Weird Things - Part Ⅱ

> Published at 2025-02-08T11:06:16+02:00; Updated at 2026-12-13

Every so often, I come across random, weird, and unexpected things on the internet. I thought it would be neat to share them here from time to time. This is the second run.

[2024-07-05 Random Weird Things - Part Ⅰ](./2024-07-05-random-weird-things.md)  
[2025-02-08 Random Weird Things - Part Ⅱ (You are currently reading this)](./2025-02-08-random-weird-things-ii.md)  
[2025-08-15 Random Weird Things - Part Ⅲ](./2025-08-15-random-weird-things-iii.md)  
[2026-06-06 Random Weird Things - Part Ⅳ](./2026-06-06-random-weird-things-iv.md)  
[2026-12-13 Random Weird Things - Part Ⅴ](./2026-12-13-random-weird-things-v.md)  

```
/\_/\           /\_/\
( o.o ) WHOA!! ( o.o )
> ^ <           > ^ <
/   \    MOEEW! /   \
/______\       /______\
```

## Table of Contents

* [⇢ Random Weird Things - Part Ⅱ](#random-weird-things---part-)
* [⇢ ⇢ 11. The SQLite codebase is a gem](#11-the-sqlite-codebase-is-a-gem)
* [⇢ ⇢ Go Programming](#go-programming)
* [⇢ ⇢ ⇢ 12. Official Go font](#12-official-go-font)
* [⇢ ⇢ ⇢ 13. Go functions can have methods](#13-go-functions-can-have-methods)
* [⇢ ⇢ macOS](#macos)
* [⇢ ⇢ ⇢ 14. ß and ss are treated the same](#14--and-ss-are-treated-the-same)
* [⇢ ⇢ ⇢ 15. Colon as file path separator](#15-colon-as-file-path-separator)
* [⇢ ⇢ 16. Polyglots - programs written in multiple languages](#16-polyglots---programs-written-in-multiple-languages)
* [⇢ ⇢ 17. Languages, where indices start at 1](#17-languages-where-indices-start-at-1)
* [⇢ ⇢ 18. Perl Poetry](#18-perl-poetry)
* [⇢ ⇢ 19. CSS3 is turing complete](#19-css3-is-turing-complete)
* [⇢ ⇢ 20. The biggest shell programs ](#20-the-biggest-shell-programs-)

## 11. The SQLite codebase is a gem

Check this out:

[![SQLite Gem](./random-weird-things-ii/sqlite-gem.png "SQLite Gem")](./random-weird-things-ii/sqlite-gem.png)  

Source:

[https://wetdry.world/@memes/112717700557038278](https://wetdry.world/@memes/112717700557038278)  

## Go Programming

### 12. Official Go font

The Go programming language has its own official font, called "Go Font." There's a monospace version for code and a proportional one for regular text.

Check out some Go code displayed using the Go font:

[![Go font code](./random-weird-things-ii/go-font-code.png "Go font code")](./random-weird-things-ii/go-font-code.png)  

[https://go.dev/blog/go-fonts](https://go.dev/blog/go-fonts)  

I found it interesting and/or weird, as Go is a programming language. Why should it bother having its own font? I have never seen another open-source project like Go do this. But I also like it. Maybe I will use it in the future for this blog :-) 

### 13. Go functions can have methods

Functions on struct types? Well known. Functions on types like `int` and `string`? It's also known of, but a bit lesser. Functions on function types? That sounds a bit funky, but it's possible, too! For demonstration, have a look at this snippet:

```go
package main

import "log"

type fun func() string

func (f fun) Bar() string {
        return "Bar"
}

func main() {
        var f fun = func() string {
                return "Foo"
        }
        log.Println("Example 1: ", f())
        log.Println("Example 2: ", f.Bar())
        log.Println("Example 3: ", fun(f.Bar).Bar())
        log.Println("Example 4: ", fun(fun(f.Bar).Bar).Bar())
}
```

It runs just fine:

```sh
❯ go run main.go
2025/02/07 22:56:14 Example 1:  Foo
2025/02/07 22:56:14 Example 2:  Bar
2025/02/07 22:56:14 Example 3:  Bar
2025/02/07 22:56:14 Example 4:  Bar
```

[![Methods on a function type, running](./random-weird-things-ii/go-func-methods.png "Methods on a function type, running")](./random-weird-things-ii/go-func-methods.png)  

## macOS

For personal computing, I don't use Apple, but I have to use it for work. 

### 14. ß and ss are treated the same

Know German? In German, the letter "sharp s" is written as ß. ß is treated the same as ss on macOS.

So "Maß" and "Mass" end up being the same filename on macOS. Check this out:

```sh
❯ touch Maß
❯ ls -l
-rw-r--r--@ 1 paul  wheel  0 Feb  7 23:02 Maß
❯ touch Mass
❯ ls -l
-rw-r--r--@ 1 paul  wheel  0 Feb  7 23:02 Maß
❯ rm Mass
❯ ls -l

❯ touch Mass
❯ ls -ltr
-rw-r--r--@ 1 paul  wheel  0 Feb  7 23:02 Mass
❯ rm Maß
❯ ls -l

```

[![Maß and Mass are the same file on macOS](./random-weird-things-ii/macos-sharp-s.png "Maß and Mass are the same file on macOS")](./random-weird-things-ii/macos-sharp-s.png)  

### 15. Colon as file path separator

MacOS can use the colon as a file path separator on its ADFS (file system). A typical ADFS file pathname on a hard disc might be:

```
ADFS::4.$.Documents.Techwriter.Myfile
```

I can't reproduce this on my (work) Mac, though, as it now uses the APFS file system. ADFS is old; APFS is what Macs use now.

[https://social.jvns.ca/@b0rk/113041293527832730](https://social.jvns.ca/@b0rk/113041293527832730)  

[![Julia Evans' thread about colons in macOS file names](./random-weird-things-ii/colon-path-separator.png "Julia Evans' thread about colons in macOS file names")](./random-weird-things-ii/colon-path-separator.png)  

## 16. Polyglots - programs written in multiple languages

A polyglot is a program that is valid in multiple programming languages without any changes. People write them for fun, exploiting syntax overlaps between the languages.

Check out my very own polyglot:

[The `fibonatti.pl.c` Polyglot](./2014-03-24-the-fibonacci.pl.c-polyglot.md)  

[![fibonacci.pl.c compiled with GCC and run with Perl](./random-weird-things-ii/polyglot.png "fibonacci.pl.c compiled with GCC and run with Perl")](./random-weird-things-ii/polyglot.png)  

## 17. Languages, where indices start at 1

Some languages start array indices at 1 instead of 0. Switching between those and the usual 0-based ones (C, Java, Python, ...) is a nice source of off-by-one errors.

Languages with one-based indexing:

* Fortran
* MATLAB
* Lua
* R (for vectors and lists)
* Smalltalk
* Julia (by default, although zero-based indexing is also possible)

`foo.lua` example:

```lua
arr = {10, 20, 30, 40, 50}
print(arr[1]) -- Accessing the first element
```

```sh
❯ lua foo.lua
10
```

[![Lua starts counting at 1, and arr[0] is nil](./random-weird-things-ii/lua-index.png "Lua starts counting at 1, and arr[0] is nil")](./random-weird-things-ii/lua-index.png)  

## 18. Perl Poetry

Perl Poetry is Perl code written as a poem. It has to be syntactically valid Perl and still read as a poem. Perl's syntax is loose enough to make that possible.

See this Poetry of my own; the Perl interpreter does not yield any syntax error parsing that. But also, the Peom doesn't do anything useful then executed:

```perl
# (C) 2006 by Paul C. Buetow

Christmas:{time;#!!!

Children: do tell $wishes;

Santa: for $each (@children) { 
BEGIN { read $each, $their, wishes and study them; use Memoize#ing

} use constant gift, 'wrapping'; 
package Gifts; pack $each, gift and bless $each and goto deliver
or do import if not local $available,!!! HO, HO, HO;

redo Santa, pipe $gifts, to_childs;
redo Santa and do return if last one, is, delivered; 

deliver: gift and require diagnostics if our $gifts ,not break;
do{ use NEXT; time; tied $gifts} if broken and dump the, broken, ones;
The_children: sleep and wait for (each %gift) and try { to => untie $gifts };

redo Santa, pipe $gifts, to_childs;
redo Santa and do return if last one, is, delivered; 

The_christmas_tree: formline s/ /childrens/, $gifts;
alarm and warn if not exists $Christmas{ tree}, @t, $ENV{HOME};  
write <<EMail
 to the parents to buy a new christmas tree!!!!111
 and send the
EMail
;wait and redo deliver until defined local $tree;

redo Santa, pipe $gifts, to_childs;
redo Santa and do return if last one, is, delivered ;}

END {} our $mission and do sleep until next Christmas ;}

__END__

This is perl, v5.8.8 built for i386-freebsd-64int
```

[More Perl Poetry of mine](./2008-06-26-perl-poetry.md)  

[![The poem still compiles on Perl 5.28, but not on Perl 5.44 anymore](./random-weird-things-ii/perl-poetry.png "The poem still compiles on Perl 5.28, but not on Perl 5.44 anymore")](./random-weird-things-ii/perl-poetry.png)  

## 19. CSS3 is turing complete

Turns out CSS3 is Turing complete. You can simulate a Turing machine with nothing but CSS animations and styles, without any JavaScript. Keyframe animations can encode state transitions, which is wild considering CSS is supposed to just make things look pretty.

[Is CSS turing complete?](https://stackoverflow.com/questions/2497146/is-css-turing-complete)  

Check out this 100% CSS implementation of the Conways Game of Life:

[![./random-weird-things-ii/css-conway.png](./random-weird-things-ii/css-conway.png)](./random-weird-things-ii/css-conway.png)  

[CSS Conways Game of Life](https://github.com/propjockey/css-conways-game-of-life)  

Conway's Game of Life is itself Turing complete, so if you can implement it in CSS, CSS must be Turing complete too.

## 20. The biggest shell programs 

One would think that shell scripts are only suitable for small tasks. Well, I must be wrong, as there are huge shell programs out there (up to 87k LOC) which aren't auto-generated but hand-written!

[The Biggest Sell Programs in the World](https://github.com/oils-for-unix/oils/wiki/The-Biggest-Shell-Programs-in-the-World)  

My Gemtexter (bash) is only 1329 LOC as of now. So it's tiny.

[Gemtexter - One Bash script to rule it all](./2021-06-05-gemtexter-one-bash-script-to-rule-it-all.md)  

[![The Biggest Shell Programs in the World wiki page](./random-weird-things-ii/biggest-shell-programs.png "The Biggest Shell Programs in the World wiki page")](./random-weird-things-ii/biggest-shell-programs.png)  

I hope you had some fun. E-Mail your comments to `paul@nospam.buetow.org` :-)

[Next: Random Weird Things - Part Ⅲ](./2025-08-15-random-weird-things-iii.md)  

[Back to the main site](../)  
