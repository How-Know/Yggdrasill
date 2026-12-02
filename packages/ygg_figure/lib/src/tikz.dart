import 'geom.dart';
import 'scene.dart';

/// 계산된 그림을 인쇄용 TikZ 로 적는다.
///
/// 좌표는 엔진이 이미 다 계산했으므로 TikZ 는 받은 좌표대로 긋기만 한다. 글자만 XeLaTeX 이
/// 본문과 같은 글꼴로 조판한다. 그림의 크기는 엔진이 정한 그림판 크기로 고정된다.
String sceneToTikz(Scene scene) {
  final b = StringBuffer();
  b.writeln('% ygg-figure engine=${scene.engine} style=${scene.style}');
  b.writeln(r'\begin{tikzpicture}[x=1mm,y=-1mm,line join=round]');
  b.writeln('\\useasboundingbox (0,0) rectangle (${_f(scene.width)},${_f(scene.height)});');
  // 무거운 그림(원본을 본뜬 삽화)은 점이 수만 개라, TikZ 가 좌표를 하나씩 읽는 데 인쇄 시간이 크게 든다.
  // 그런 그림의 칠하기 길은 pgf 의 빠른 명령으로 적는다(같은 모양, 조판은 다섯 배쯤 빠르다).
  // 가벼운 그림은 지금까지와 한 글자도 다르지 않게 적는다.
  final points = scene.items.whereType<PathItem>().fold<int>(0, (sum, item) => sum + item.path.pts.length);
  final heavy = points >= _quickFillScenePoints;
  for (final item in scene.items) {
    switch (item) {
      case PathItem() when heavy && item.stroke == null && item.fill != null && item.path.pts.length >= _quickFillPathPoints:
        b.writeln(_quickFill(item));
      case PathItem():
        final opts = <String>[];
        final fill = item.fill;
        if (fill != null) {
          opts.add('fill=${_gray(fill)}');
          if (item.evenOdd) opts.add('even odd rule');
        }
        final stroke = item.stroke;
        if (stroke != null) {
          opts.add('draw');
          opts.add('line width=${_f(stroke.width)}mm');
          opts.add(stroke.roundCap ? 'line cap=round' : 'line cap=butt');
          final dash = stroke.dash;
          if (dash != null) opts.add('dash pattern=on ${_f(dash[0])}mm off ${_f(dash[1])}mm');
        }
        b.writeln('\\path[${opts.join(',')}] ${_path(item.path)};');
      case TextItem():
        final opts = <String>[
          'outer sep=0pt',
          item.background ? 'inner sep=${_f(item.backgroundPad)}mm,fill=white' : 'inner sep=0pt',
          item.anchorDeg == null ? 'anchor=center' : 'anchor=${_f(item.anchorDeg!)}',
          if (item.gray != null) 'text=${_gray(item.gray!)}',
          if (item.rotateDeg != 0) 'rotate=${_f(item.rotateDeg)}',
        ];
        final size = '\\fontsize{${_f(item.sizePt)}pt}{${_f(item.sizePt * 1.2)}pt}\\selectfont ';
        final body = item.raw ? item.tex : '\$${item.tex}\$';
        b.writeln('\\node[${opts.join(',')}] at (${_f(item.pos.x)},${_f(item.pos.y)}) {$size$body};');
    }
  }
  b.writeln(r'\end{tikzpicture}%');
  return b.toString();
}

/// 그림 한 장만 든 문서(그림판 크기 = 종이 크기). 겹쳐 비교와 미리보기에 쓴다.
/// 수식 글꼴은 v2 인쇄 문서와 같다(Latin Modern Math).
String standaloneDocument(Scene scene) {
  final tikz = sceneToTikz(scene);
  final hangul = RegExp(r'[\u1100-\u11FF\u3130-\u318F\uAC00-\uD7A3]').hasMatch(tikz);
  return [
    r'\documentclass{article}',
    '\\usepackage[paperwidth=${_f(scene.width)}mm,paperheight=${_f(scene.height)}mm,margin=0mm]{geometry}',
    r'\usepackage{fontspec}',
    r'\usepackage{amsmath,amssymb}',
    r'\usepackage{unicode-math}',
    r'\setmathfont{Latin Modern Math}',
    if (hangul) r'\usepackage{kotex}',
    r'\usepackage{tikz}',
    r'\pagestyle{empty}',
    r'\setlength{\parindent}{0pt}',
    r'\begin{document}%',
    r'\vbox to \paperheight{\offinterlineskip\hbox to \paperwidth{%',
    tikz,
    r'\hss}\vss}%',
    r'\end{document}',
    '',
  ].join('\n');
}

String _path(Path2 path) {
  final b = StringBuffer();
  var i = 0;
  for (final c in path.cmds) {
    switch (c) {
      case Cmd.move:
        if (b.isNotEmpty) b.write(' ');
        b.write(_pt(path.pts[i]));
        i += 1;
      case Cmd.line:
        b.write(' -- ${_pt(path.pts[i])}');
        i += 1;
      case Cmd.cubic:
        b.write(' .. controls ${_pt(path.pts[i])} and ${_pt(path.pts[i + 1])} .. ${_pt(path.pts[i + 2])}');
        i += 3;
      case Cmd.close:
        b.write(' -- cycle');
    }
  }
  return b.toString();
}

/// 그림 전체의 점이 이만큼을 넘으면 무거운 그림으로 본다(함수 그래프·도형 그림은 수백~수천 점이다).
const _quickFillScenePoints = 6000;

/// 무거운 그림에서도 점이 이보다 적은 길은 여느 때처럼 적는다.
const _quickFillPathPoints = 16;

/// 칠하기만 하는 길을 pgf 의 빠른 명령으로 적는다. 좌표는 그림판 기준 mm 이고, 그림의 y 축이
/// 아래로 자라므로(y=-1mm) 세로 값의 부호를 바꿔 적는다. 빠른 명령은 그림 테두리 상자를 넓히지
/// 않는데, 테두리 상자는 그림판 크기로 따로 정해 두었으므로 상관없다.
String _quickFill(PathItem item) {
  final b = StringBuffer('\\begin{pgfscope}\\pgfsetfillcolor{${_gray(item.fill!)}}');
  if (item.evenOdd) b.write(r'\pgfseteorule');
  final pts = item.path.pts;
  String at(P p) => '{${_f(p.x)}mm}{${_f(-p.y)}mm}';
  var i = 0;
  for (final c in item.path.cmds) {
    switch (c) {
      case Cmd.move:
        b.write('\\pgfpathqmoveto${at(pts[i])}');
        i += 1;
      case Cmd.line:
        b.write('\\pgfpathqlineto${at(pts[i])}');
        i += 1;
      case Cmd.cubic:
        b.write('\\pgfpathqcurveto${at(pts[i])}${at(pts[i + 1])}${at(pts[i + 2])}');
        i += 3;
      case Cmd.close:
        b.write(r'\pgfpathclose');
    }
  }
  b.write(r'\pgfusepathqfill\end{pgfscope}');
  return b.toString();
}

String _pt(P p) => '(${_f(p.x)},${_f(p.y)})';

/// 밝기(0=검정, 1=흰색) → TikZ 색 이름.
String _gray(double v) => v <= 0 ? 'black' : (v >= 1 ? 'white' : 'black!${_f((1 - v) * 100)}');

/// 소수 셋째 자리(0.001mm)까지. 같은 그림은 언제나 같은 글자열이 되게 한다.
String _f(double v) {
  var s = v.toStringAsFixed(3);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s == '-0' ? '0' : s;
}
