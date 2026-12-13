import { observe } from './observations.mjs';
import {metadataDifferences, referenceSpanMetadata} from './metadata-diff.mjs';
import {createHash} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {mkdirSync,readFileSync,writeFileSync} from 'node:fs';
import {dirname,resolve} from 'node:path';
import {pathToFileURL} from 'node:url';
const [refPath, cli, outArg] = process.argv.slice(2);
if (!refPath || !cli) throw new Error('Usage: node scripts/audit-syntax.mjs <lovely-mermaid/dist/index.js> <meruni> [output directory]');
const out = resolve(outArg ?? 'fixtures/parity');
mkdirSync(out, {recursive:true});
const path = resolve(refPath);
const pkg = JSON.parse(readFileSync(resolve(dirname(path), '..', 'package.json'), 'utf8'));
if (pkg.name !== 'lovely-mermaid' || pkg.version !== '0.3.3') throw new Error('Expected lovely-mermaid 0.3.3');
const {render,diagramKind}=await import(pathToFileURL(path));
const fixtures = [];
function add(kind, cases) {
 for(const [id, body, note, header=kind] of cases) fixtures.push({id:`${kind}/${id}`,note:note??'',source:`${header}\n${body}`});
}
add('timeline',[
 ['baseline','title 发布计划\nsection 准备\n2025 : 基础库 : CLI\n : 样例\nsection 发布\n2026 : 插件'],
 ['bare-semicolon','2024; 2025 : Build; : Ship'],
 ['same-period','2025 : Build\n2025 : Ship'],
 ['inline-comment','2025 : Build %% hide this'],
 ['entity','title A &amp; B\n2025 : &lt;Ship&gt;'],
 ['html-break','2025 : first<br/>second'],
 ['last-title','title old\ntitle new\n2025 : Ship'],
 ['header-semicolon','',null,'timeline; 2025 : Ship'],
 ['ignored-header-title','2025 : Ship','no-op header title','timeline title Banner'],
 ['dropped-malformed',': orphan\n2025 : Ship','reference recovery'],
 ['frontmatter','2025 : Ship',null,'---\ntitle: ignored\n---\ntimeline'],
]);
add('gitGraph',[
 ['baseline','commit id: "init"\nbranch a\ncommit id: "a" tag: "beta"\ncheckout main\nbranch b\ncommit id: "b"\ncheckout main\nmerge b\nmerge a id: "together" tag: "v1"'],
 ['branch-head','commit id: "init"\nbranch child\ncommit id: "one"\ncheckout main\nbranch sibling\ncommit id: "two"\ncheckout main\nmerge child'],
 ['switch-cherry','commit\nbranch "复习 标签"\ncommit id: "修复"\nswitch main\ncherry-pick id: "修复" tag: "picked"'],
 ['merge-left','commit\nbranch b\ncommit\ncheckout main\ncommit\ncheckout b\nmerge main'],
 ['body-semicolon','commit id:"a"; branch b; commit id:"b"'],
 ['header-semicolon','',null,'gitGraph:; commit id:"a"; commit id:"b"'],
 ['inline-comment','commit id:"one" %% hide'],
 ['escaped-quote','commit id:"a \\"b\\""','inspect malformed quote treatment'],
 ['clean-id','commit id:"&lt;A&gt;<br/>B"'],
 ['empty-id','commit id:""'],
 ['empty-tag','commit tag:""'],
 ['unknown-picked','commit id:"bar"\ncherry-pick id:"missing"','reference draws caption without validating source history'],
 ['anonymous-picked','commit id:"bar"\ncherry-pick','reference draws auto ID even without a picked parent'],
 ['branch-order','commit\nbranch a order: 20\ncommit\ncheckout main\nbranch b order: 1\ncommit\ncheckout main\nmerge b','order is ignored by reference'],
 ['commit-type','commit id:"a" type:HIGHLIGHT','type is ignored by reference'],
 ['ignored-header-direction','commit id:"a"\ncommit id:"b"','no-op header direction','gitGraph LR'],
 ['dropped-checkout','commit\ncheckout not-a-branch\ncommit id:"second"','reference recovery'],
]);
add('pie',[
 ['baseline','"A" : 65\n"B" : 25\n"C" : 10'],
 ['fractional-bar','"A" : 13\n"B" : 87','1/8 fractions vs whole-cell rounding'],
 ['tiny-sliver','"A" : 0.0001\n"B" : 100','positive value always shows at least a sliver'],
 ['zero','"A" : 0\n"B" : 5'],
 ['all-zero','"A" : 0\n"B" : 0'],
 ['duplicate-label','"A" : 1\n"A" : 2'],
 ['bare-label','first : 5\nsecond : 3'],
 ['quoted-colon','"URI:port" : 5\n"other" : 5'],
 ['escaped-quote','"URI \\"label\\":port" : 5\n"other" : 5'],
 ['entities','"Jack &amp; Jill" : 5\n"other" : 5'],
 ['max-label','"abcdefghijklmnopqrstuvwxyz0123456789" : 5\n"other" : 5','reference label bound 24 columns'],
 ['body-semicolon','"A" : 1; "B" : 2'],
 ['inline-comment','"A" : 5 %% hide\n"B" : 5'],
 ['last-title','title old\n"A" : 10\ntitle new'],
 ['inline-title','"A" : 10',null,'pie showData title Release plan'],
 ['showdata-case','"A" : 10',null,'PIE showdata'],
 ['value-display','"A" : 1.000e1\n"B" : 02.0\n"C" : +3.5','reference normalized numeric display','pie showData'],
 ['number-coercion','zeroLike :\nhex : 0x10\nbin : 0b10\noct : 0o10','JS Number() coercion, not documented grammar','pie showData'],
 ['long-title','"A" : 1','reference clips title to width','pie title This title intentionally exceeds the default chart width by a lot'],
 ['negative-dropped','"invalid" : -3\n"valid" : 2','reference recovery'],
]);
add('mindmap',[
 ['shapes','  root((Project))\n    a[Square]\n    b(Round)\n    c))Cloud((\n    d(-Bang-)\n    e{{Hex}}\n    f plain'],
 ['multiple-roots',' Root1\n   Child 1\n\n Root2\n   Child 2'],
 ['tabs-mixed','\tRoot\n\t\tChild\n  Sibling'],
 ['inline-comment',' Root %% Comment\n   Child %% another'],
 ['quoted-comment',' Root\n   a["Do not render %% this"]','reference strips raw comments even in quotes'],
 ['html-label-cleanup',' Root &amp; Branch\n   n["A &lt; B"]\n   a(A<br/>B)'],
 ['long-label',' Root\n   abcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'],
 ['malformed-shape',' Root\n   a(())\n   b[open\n   good','reference falls back/lossily recovers'],
 ['decorations',' Root\n   ::icon(fa fa-book)\n   :::urgent\n   Child','decorations consumed without output'],
 ['comment-before-heading',' Root','possible raw header reference quirk','%% comment\nmindmap'],
 ['frontmatter',' Root\n   Child',null,'---\ntitle: ignored\n---\nmindmap'],
]);
add('classDiagram',[
 ['baseline','class Dog {\n +String name\n +bark()\n}\nclass Animal\nAnimal <|-- Dog : inherits'],
 ['line-member-annotation','Repository : +String url\nRepository : +fetch() void\n<<interface>> Repository'],
 ['generics','class List~T~ {\n +List~T~ data\n +append(T value)\n}'],
 ['custom-label','class A["Public API"]\nA --> B'],
 ['inline-annotation','class Parser {\n <<interface>>\n +read()\n}'],
 ['cardinality','A "1" --> "0..*" B : uses'],
 ['relation-html','A --> B : &lt;tag&gt;'],
 ['direction-BT','direction BT\nA *-- B : owns'],
 ['direction-RL','direction RL\nA --> B'],
 ['implicit-nodes','A -- B\nB -- C\nA -- D'],
 ['cycle','A --> B\nB --> C\nC --> A'],
 ['self-loop','A --> A : self'],
 ['parallel-edges','A --> B : first\nA ..> B : second'],
 ['inline-body','class A { +String name; +fetch() }\nA --> B'],
 ['inline-comment','class A %% no render\nA --> B'],
 ['body-semicolon','class A; class B; A --> B'],
 ['invalid-body','class invalid name {\n foo()\n}\nGood : fine','reference recovery'],
 ['header-semicolon','',null,'classDiagram-v2; A --> B'],
 ['frontmatter','A --> B',null,'---\ntitle: ignored\n---\nclassDiagram'],
 ['metadata-identifiers', 'class 服务:::hot; class alpha.beta; class alpha.beta cool; click 服务 "/service"; classDef hot fill:#f96; classDef cool fill:#36a'],
 ['href-tooltip','A --> B\nlink A "https://example.test" "Tooltip"','same passive href suffix case as flowchart'],
 ['class-metadata','classDef hot fill:#f96,stroke:#333\nclass A:::hot\nclass B\nclass B hot\nA --> B','classes and classDefs metadata'],
 ['cssClass','A --> B\nclassDef hot fill:#f96\ncssClass "A,B" hot','classes and classDefs metadata'],
 ['hrefs','A --> B\nlink A "https://example.test/a"\nclick B href "https://example.test/b"','href metadata only, no network'],
 ['ignored-directives','A --> B\nstyle A fill:#f96\nnote for A "hello"\ncallback A callbackFn','style, note and callback ignored'],
 ['namespace','namespace Demo {\n class A\n class B\n}\nA --> B','reference flattens grouping'],
 ['invalid-statement','this is invalid\nA --> B','reference recovery'],
 ...['<|--','--|>','<|..','..|>','*--','--*','o--','--o','<--','-->','<..','..>','--','..'].map(op=>['relation-'+op,'direction LR\nA '+op+' B : relation']),
]);
add('flowchart',[
 ['frame-markup','subgraph box["A &amp; B"]\nA --> B\nend','display label normalized before measuring nested frame','flowchart LR'],
 ['label-markup','A["A &amp; B<br/>Next"] -->|"&lt;tag&gt;"| B','reference normalizes labels; Meruni uses separate topology-preserving legends','flowchart LR'],
 ['href-tooltip','A --> B\nclick A href "https://example.test" "Tooltip" _blank','keep only the safe href; tooltip and target are not emitted','flowchart LR'],
 ['unicode-clusters',readFileSync(new URL('../fixtures/flow-unicode.mmd', import.meta.url),'utf8').split('\n').slice(1).join('\n'),'register width and metadata for accent, emoji ligature and flag','flowchart LR'],
 ['unicode-id','ñ --> かな','Latin accents and kana as node IDs','flowchart LR'],
 ['han-id','服务 --> 客户','reference accepts Han identifiers, not just Han display labels','flowchart LR'],
 ['invisible-edge','A ~~~ B','reference rejects the operator and drops the remainder','flowchart LR'],
 ['multi-endpoints',readFileSync(new URL('../fixtures/flow-multi-endpoints.mmd', import.meta.url),'utf8').split('\n').slice(1).join('\n'),'all six arrows preserved, including four labelled edge instances','flowchart LR'],
 ['multi-reversed','A & B <-- C & D; C & D ==> E','reverse each pair; next chain segment retains written endpoints','flowchart TD'],
 ['multi-decorated','A & B o---x C', 'shared ref port merges multiplicity; Meruni preserves both ends','flowchart LR'],
 ['multi-decorated-grid','A & B o---x C & D', 'four independent wires and eight endpoints; reference overlays shared ports','flowchart LR'],
 ['multi-4x4-routing','A & B & C & D --> E & F & G & H','16 independent routes with verified endpoint pairs; reference merges shared trunks','flowchart LR'],
 ['multi-scoped','subgraph Box; In --> X & Y; end; X & Y --> Out','Meruni routes to real X and Y across the frame, not its proxy','flowchart TD'],
 ['multi-styled','source-node:::hot & other --> end-node; classDef hot fill:#f96','kebab-case inline metadata plus fan-out','flowchart LR'],
 ['cycle','A --> B --> A',null,'flowchart LR'],
 ['self-loop','A --> A',null,'flowchart TD'],
 ['nested-frames','subgraph outer[Outer]\nsubgraph inner[Inner]\nA --> B\nend\nend'],
 ['nested-subgraph','subgraph outer[Outer]\nsubgraph inner[Inner]\nA --> B\nend\nend\nB --> C'],
 ['node-shape-v2','A@{ shape: cyl, label: Store } --> B'],
 ['thick-link','A ==>|thick| B'],
 ['end-markers','A --o B\nB --x C'],
 ['node-link','A --> B\nclick A "https://example.test/view"','metadata only; no network'],
 ['style-class','A:::hot --> B\nclassDef hot fill:#f96','metadata'],
]);
add('sequenceDiagram',[
 ['self-call','A->>A: reload'],
 ['left-right-over-notes','Note left of A: before\nA->>B: send\nNote right of B: after\nNote over A,B: both'],
 ['alt-loop','alt pass\nA->>B: yes\nloop retry\nB-->>A: again\nend\nelse fail\nB-->>A: no\nend'],
 ['activation','autonumber\nA->>+B: request\nB-->>-A: reply'],
]);
add('stateDiagram-v2',[
 ['metadata',readFileSync(new URL('../fixtures/state-metadata.mmd', import.meta.url),'utf8').split('\n').slice(1).join('\n'),'state styles on an aliased and an implicit node'],
 ['metadata-nested',readFileSync(new URL('../fixtures/state-metadata-nested.mmd', import.meta.url),'utf8').split('\n').slice(1).join('\n'),'leaf ownership across parallel regions, composite frame assignment ignored by reference'],
 ['cross-scope-out','state Work {\n A --> B\n}\nB --> Outside : leave','reference substitutes the containing frame; Meruni routes the true member port'],
 ['cross-scope-in','state Work {\n A --> B\n}\nOutside --> A : enter','reference substitutes the containing frame; Meruni routes the true member port'],
 ['cross-mixed',readFileSync(new URL('../fixtures/state-cross-mixed.mmd', import.meta.url),'utf8').split('\n').slice(1).join('\n'),'mixed-axis route, pseudo state, actual leaf, and metadata together'],
 ['cross-sibling','state Left {\n A --> B\n}\nstate Right {\n state B\n B --> C\n}','declared sibling target with no duplicated box'],

 ['state-notes','A --> B\nnote right of A: remark','reference ignores this command without drawing the note'],
 ['composite','state Work {\n [*] --> Init\n Init --> Run\n}\n[*] --> Work'],
 ['regions','state Work {\n A --> B\n --\n C --> D\n}\n[*] --> Work'],
 ['choice','state Choice <<choice>>\n[*] --> Choice\nChoice --> Yes: good\nChoice --> No: bad'],
 ['description','A: Idle\nA --> B\nB --> A'],
 ['repeated-description','A: Queueing\nA: Retrying\nA --> B','keep both descriptions in the same node before the transition'],
]);
add('erDiagram',[
 ['encoded-relation','A ||--o{ B : "uses &amp; serves"','one decoded ampersand in the relation label'],
 ['quoted-name','"Sales Team" ||--o{ Deal : owns'],
 ['alias-body','Customer["Customer Account"] {\n string id PK "primary key"\n}\nCustomer ||--o{ Deal : owns'],
 ['array-and-key-list','User {\n string[] tags\n string email PK,UK "mail"\n}','bracketed type and comma-joined key annotations'],
 ['fan-in-out','A ||--o{ B : has\nA |o..|{ C : controls\nB ||--|| C : uses'],
 ['cycle','A ||--o{ B : has\nB |o..|{ A : back'],
 ['parallel','A ||--o{ B : has\nA |o..|{ B : refers'],
]);
function reference(source) {
 try {
  const r=render(source); if(!r)return {status:'null',kind:diagramKind(source)};
  return {status:'art',width:r.width,lines:r.plain,spans:r.styled.map(row=>row.map(s=>[s.text,s.role])),metadata:referenceSpanMetadata(r.styled),warnings:r.warnings,classDefs:r.classDefs};
 } catch(e) { return {status:'throws', message:String(e)}; }
}
function candidate(source) {
 const p=spawnSync(cli,['--json','--columns','180'],{input:source+'\n',encoding:'utf8'});
 let r; try {r=JSON.parse(p.stdout);}catch(e){return {status:'unreadable',code:p.status,stderr:p.stderr};}
 if(r.error)return {status:'error',code:p.status,error:r.error};
 if(r.protocol_version!==2)throw new Error('unexpected Meruni JSON version');
 r=observe(r.frame,source);
 return {status:'art',width:r.width,lines:r.lines,spans:r.spans,metadata:r.spanMetadata ?? [],warnings:r.warnings,classDefs:r.classDefs ?? {}};
}
const eq=(x,y)=>JSON.stringify(x)===JSON.stringify(y);
const results=fixtures.map(row=>{
 const ref=reference(row.source),meruni=candidate(row.source);
 let delta = [ref.status,meruni.status].join('/');
 if(ref.status==='art'&&meruni.status==='art') {
  const parts=['width','lines','spans','warnings'].filter(k=>!eq(ref[k],meruni[k]));
  parts.push(...metadataDifferences(ref,meruni,!parts.some(p=>p !== 'warnings')));
  delta=parts.join(',')||'exact';
 }
 return {...row,ref,meruni,delta};
});
const sha = createHash('sha256').update(readFileSync(cli)).digest('hex');
const prefix=out+'/syntax-audit';
writeFileSync(prefix+'.json',JSON.stringify({sha,results},null,2)+'\n');
const cols=[['id','reference','meruni','delta','reference_width','meruni_width','reference_warnings','input','note'],...results.map(r=>[r.id,r.ref.status,r.meruni.status,r.delta,r.ref.width??'',r.meruni.width??'',(r.ref.warnings??[]).join('; '),r.source,r.note])];
writeFileSync(prefix+'.tsv',cols.map(row=>row.map(s=>String(s).replaceAll('\t','\\t').replaceAll('\n','\\n')).join('\t')).join('\n')+'\n');
console.log(sha,results.length,results.filter(r=>r.delta==='exact').length);
