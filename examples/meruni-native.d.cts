export type Role = 'border' | 'text' | 'edge' | 'edgeLabel' | 'title' | 'none';
export type Kind = 'node' | 'group' | 'relationship' | 'participant' | 'message' | 'note' |
  'divider' | 'slice' | 'period' | 'branch' | 'commit' | 'task' | 'series' | 'axis' | 'heading';
export interface Range { start: number; end: number }
export interface Size { width: number; height: number }
export interface Rect extends Size { x: number; y: number }
export interface Memory { peak: number; retained: number }
export interface Notice {
  kind: 'collapsed' | 'invisible_style' | 'static_animation' | 'unsupported_animation' | 'omitted_icon' | 'grouped_link';
  range?: Range;
  message: string;
}
export interface Failure {
  stage: 'parse' | 'layout' | 'render';
  code: 'invalid_argument' | 'invalid_utf8' | 'unsafe_text' | 'unsafe_link' | 'invalid_syntax' |
    'unsupported_syntax' | 'unresolved_reference' | 'no_fit' | 'layout_unsupported' |
    'limit_exceeded' | 'cancelled' | 'out_of_memory' | 'internal_error';
  message: string;
  range?: Range;
  expected?: 'statement' | 'endpoint';
  resource?: string;
  maximum?: number;
  columns?: number;
  rows?: number;
}
export type Outcome<T> = T | { error: Failure };
export interface Limits {
  max_bytes?: number;
  max_candidates?: number;
  max_output_bytes?: number;
  max_input_bytes?: number;
  max_cells?: number;
  max_nodes?: number;
  max_edges?: number;
  max_scopes?: number;
  max_participants?: number;
  max_sequence_items?: number;
  max_activations?: number;
  max_pie_slices?: number;
  max_class_defs?: number;
  max_timeline_rows?: number;
  max_mindmap_nodes?: number;
  max_mindmap_depth?: number;
  max_git_branches?: number;
  max_git_commits?: number;
  max_box_members?: number;
  max_gantt_tasks?: number;
  max_xy_points?: number;
  max_search_steps?: number;
}
export interface Run { limits?: Limits }
export interface Viewport extends Run { columns?: number; rows?: number }
export interface Paint extends Run { palette?: 'standard' | 'truecolor'; useClassColors?: boolean }
export interface Element {
  id: number;
  kind: Kind;
  key: string;
  scope: string;
  ranges: Range[];
  representative?: number;
  relation?: { ends: [number, number]; marks: [string, string]; cards: [string, string] };
}
export interface Region { rect: Rect; role: Role }
export interface Point { x: number; y: number }
export interface Segment { from: Point; to: Point }
export interface Placement {
  element: Element;
  visibility: 'visible' | 'collapsed' | 'hidden';
  regions: Region[];
  segments: Segment[];
}
export type Span = [start: number, end: number, role: Role, style?: number];
export interface Line { text: string; spans: Span[] }
export interface Frame extends Size {
  lines: Line[];
  styles: { classes: string[]; href?: string }[];
  definitions: { name: string; properties: [string, string][] }[];
  diagnostics: Notice[];
  ansi?: string;
}
interface Handle {
  memory(): Outcome<Memory>;
  diagnostics(): Outcome<Notice[]>;
  close(): null;
}
export interface Diagram extends Handle {
  elements(): Outcome<Element[]>;
  elementsAt(byte: number): Outcome<Element[]>;
  layout(options?: Viewport): Outcome<Layout>;
  render(options?: Viewport & Paint): Outcome<Frame>;
}
export interface Layout extends Handle {
  size(): Outcome<Size>;
  hitTest(x: number, y: number): Outcome<{ ids: number[]; role: Role }>;
  element(id: number): Outcome<Placement | null>;
  render(options?: Paint): Outcome<Frame>;
}
export interface MeruniNative {
  parse(source: string, options?: Run): Outcome<Diagram>;
  render(source: string, options?: Viewport & Paint): Outcome<Frame>;
}
