import { useRef, type RefObject } from "react";
  const tokens = /(--[^\n]*|\/\*[\s\S]*?\*\/|'(?:''|[^'])*'|"(?:[^"]|"")*"|\b(?:select|from|where|and|or|not|as|by|order|group|having|join|left|outer|right|inner|on|asc|desc|limit|offset|with|over|partition|case|when|then|else|end|null|is|in|distinct|filter|count|sum|avg|coalesce|create|index|table|begin|commit|rollback|insert|into|update|delete|analyze|explain|set|returning|values|union|all|true|false)\b|\b\d+(?:\.\d+)?\b)/gi;

export function Editor({sql,edit,editor,run}: {sql:string,edit:(sql:string)=>void,editor:RefObject<HTMLTextAreaElement|null>,run:()=>void}) {
  const gutter = useRef<HTMLPreElement>(null);
  const syntax = useRef<HTMLPreElement>(null);
  const parts = [];
  let previous = 0;
  for (const match of sql.matchAll(tokens)) {
    parts.push(sql.slice(previous,match.index));
    const word = match[0];
    const kind = word.startsWith("--") || word.startsWith("/*") ? "comment" : /^['"]/.test(word) ? "string" : /^\d/.test(word) ? "num" : "key";
    parts.push(<span key={match.index} className={"t-"+kind}>{word}</span>);
    previous = match.index + word.length;
  }
  return <div className="editor"><pre ref={gutter} className="gutter" aria-hidden="true">{sql.split("\n").map((_,i)=>i+1).join("\n")+"\n"}</pre>
    <div className="code-stack"><pre ref={syntax} id="syntax" aria-hidden="true">{parts}{sql.slice(previous)+"\n"}</pre>
      <textarea ref={editor} id="sql" aria-label="SQL query" spellCheck={false} autoCapitalize="off" autoComplete="off" wrap="off" value={sql}
        onChange={e=>edit(e.target.value)} onScroll={e=>{
          if(gutter.current) gutter.current.scrollTop=e.currentTarget.scrollTop;
          syntax.current?.scrollTo(e.currentTarget.scrollLeft,e.currentTarget.scrollTop);
        }} onKeyDown={e=>{if(e.key==="Enter" && (e.ctrlKey || e.metaKey)){e.preventDefault();run();}}}/></div></div>;
}
