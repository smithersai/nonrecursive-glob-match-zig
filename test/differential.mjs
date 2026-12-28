// SPDX-License-Identifier: BlueOak-1.0.0
// Generate cases from the published JS implementation. No Zig outputs feed
// back into the oracle. Fields are tab-separated UTF-8, with empty fields kept.
import { Matcher } from "./package/dist/esm/index.js";

function group(pattern, inputs, opts = {}) {
  const m = new Matcher(pattern, opts);
  const form = [undefined,"NFC","NFD","NFKC","NFKD"].indexOf(opts.normalize);
  const flags = (opts.dot ? 1 : 0) | (opts.nocase ? 2 : 0) | (opts.noext ? 4 : 0) | (opts.rangeMark ? 8 : 0);
  for (const input of inputs) {
    const want = m.test(input);
    if (m.testUnchecked(input) !== want) throw new Error("reference methods disagree");
    console.log([pattern,input,flags,form,Number(want)].join("\t"));
  }
}

const samples = ["","a","b","ab","abc","aa","aaa","aab","abcax","abcay","xy","a.b",".","..","...",".a","a.","x",".x","*.js","a.js","z","|",")","(","?","*","\\","[]","]","[","-","A","é","😀","x😀","ß","ẞ","K","k","İ","ı","ſ","٤","!"," ","_","ー","0","9"];
const patterns = ["","*","?","**",".*","*.js","*.a","?.*","*.*",".",".?","..","\\*","\\?","\\","[","[]","[]a]","[a-]","[a-z]","[!a-z]","[A-Z]","[z-a]","[z-aA]","[a-c[:digit:]]","[![:graph:]]","[@-Z]","[[:print:]]","[😀-🙏]","@(a|b)","?(a|)b","*(a|b)","+(a|b)","a*a!(y|z)","!(x)","!()","@()","?()","*()","+()","!(!(a))","*(|a|?(b))","*(a|@(ab|c))","@(.*|*)","@(.|..)","+(.)","!(a).a","!(a)*","*!(b)","a!(a)b","!(.|a)","@(a|@(b|c)","a|b","?(","?(a|","@([abc]|*)","!(*.js)","x?","[\\]]"];
for (const name of ["alnum","alpha","ascii","blank","cntrl","digit","graph","lower","print","punct","space","upper","word","xdigit"]) patterns.push("[[:"+name+":]]");
// Preserve the published behavior of malformed ranges and mixed POSIX classes.
for (const pattern of ["@(a|[z-a])","[!a[:graph:]]","[[:graph:][:print:]]"]) {
  group(pattern,["a","b"," "]);
}
for (const pattern of patterns) for (const opts of [{},{dot:true},{nocase:true},{noext:true}]) group(pattern,samples,opts);

for (const normalize of ["NFC","NFD","NFKC","NFKD"]) {
  for (const pattern of ["é","e\u0301","?","??","＊","Ａ","[Ａ]","[é]","[a-z]","ﬁ","ﬃ","Å","ｘ?"]) {
    group(pattern,["e\u0301","é","Ｅ","fi","ffi","A","Å","A\u030a","*","foo","x","x1","😀"],{normalize});
  }
}

for (const pattern of ["#-05..3#","#9..1#","x#02..9#","\\#0..2#","#1..10000000000#","[#]","#-2..-01#","#0..1#*","#9007199254740992..4#"]) {
  group(pattern,["","0","1","01","00","-0","000","003","02","03","7","8","9","10","-01","-05","-1","-2","-02","x02","x07","10000000000","10000000001","#","1a","0x",pattern],{rangeMark:"#"});
}

// The escaped bracket is data. Only a later unescaped bracket can close the class.
for (const pattern of ["[a\\]", "[a\\]]"]) {
  for (const opts of [{}, {nocase:true}, {normalize:"NFC"}]) {
    group(pattern, ["a", "A", "]", "[a]", "[A]", "[a\\]"], opts);
  }
}

// Fixed seed makes every failure reproducible.
let seed = 0x5eed;
function pick(items) {
  seed = (Math.imul(1664525,seed) + 1013904223) >>> 0;
  return items[seed % items.length];
}
const atoms = ["a","b",".","*","?","[ab]","[!b]","@(a|b)","*(b|a)","!(ab)","+(a|)","?(a|b)"];
for (let k=0; k<400; ++k) {
  group(pick(atoms)+pick(atoms)+pick(atoms),Array.from({length:15},()=>pick(samples)),{dot:k%2===0});
}
