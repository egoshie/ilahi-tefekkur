import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Small, self-contained ornaments shared by the letter and exported artwork.
/// Strokes and fills live in the SVG, including on platforms without icon fonts.
enum Illumination {
  crescent('0 0 80 80', '''
    <path fill="url(#leaf)" d="M52 7A34 34 0 1 0 74 51A28 28 0 1 1 52 7Z"/>
    <path fill="none" stroke="#947135" stroke-width=".9" d="M25 16C-2 44 32 84 62 60"/>
    <path fill="url(#leaf)" d="M55 13L58 23L68 26L58 29L55 39L52 29L42 26L52 23Z"/>
    <path fill="url(#leaf)" d="M40 35L42 40L47 42L42 44L40 49L38 44L33 42L38 40Z"/>
    <circle fill="#80CBB0" cx="68" cy="12" r="2"/>
    <circle fill="#80CBB0" cx="62" cy="42" r="1.6"/>
  '''),
  rosette('0 0 80 80', '''
    <path fill="#104E42" stroke="url(#leaf)" stroke-width="2" d="M40 3L51 14H66V29L77 40L66 51V66H51L40 77L29 66H14V51L3 40L14 29V14H29Z"/>
    <g fill="none" stroke="url(#leaf)" stroke-width="1.6">
      <path d="M40 9L71 40L40 71L9 40ZM18 18H62V62H18Z"/>
      <path d="M40 18L46 26L56 24L54 34L62 40L54 46L56 56L46 54L40 62L34 54L24 56L26 46L18 40L26 34L24 24L34 26Z"/>
    </g>
    <path fill="url(#leaf)" d="M40 24L43 33L51 29L47 37L56 40L47 43L51 51L43 47L40 56L37 47L29 51L33 43L24 40L33 37L29 29L37 33Z"/>
    <circle cx="40" cy="40" r="3.8" fill="#116357"/>
  '''),
  kaaba('0 0 100 80', '''
    <path fill="#101419" stroke="#AB8545" d="M8 18L53 5L92 17V64L53 76L8 65Z"/>
    <path fill="#242A2D" d="M8.5 18L53 5.5V75.5L8.5 64.5Z"/>
    <path fill="url(#leaf)" d="M8 26L53 15L92 25V30L53 21L8 31ZM8 61L53 71L92 60V62L53 73L8 63Z"/>
    <path fill="none" stroke="#E5BD77" stroke-width="1.1" d="M8 33L53 24L92 32M53 6V74M14 34V39M22 32V37M31 30V35M40 28V33M48 27V32M78 32V37M85 34V39"/>
    <path fill="url(#leaf)" d="M60 33L73 35V60L60 63Z"/>
    <path fill="none" stroke="#835E26" stroke-width="1" d="M62 36L71 37V58L62 60ZM66 36V59M62 47H71"/>
  '''),
  corner('0 0 60 60', '''
    <g fill="none" stroke="url(#leaf)" stroke-linecap="round">
      <path stroke-width="1.5" d="M3 57V3H57M7 37Q8 19 22 21Q24 8 37 7"/>
      <path d="M7 47Q23 44 17 32C12 26 6 34 11 36Q14 38 14 34M47 7Q44 23 32 17C26 12 34 6 36 11Q38 14 34 14"/>
      <path d="M7 7H21Q8 8 7 21Z"/>
    </g>
    <path fill="url(#leaf)" d="M17 17Q26 17 30 30Q17 26 17 17ZM12 47L15 51L12 55L9 51ZM47 12L51 9L55 12L51 15Z"/>
  '''),
  flourish('0 0 170 24', '''
    <g fill="none" stroke="url(#leaf)" stroke-width="1.4" stroke-linecap="round">
      <path d="M3 12H54C73 12 57 1 54 7C51 14 68 22 79 12C68 2 62 17 71 16M167 12H116C97 12 113 1 116 7C119 14 102 22 91 12C102 2 108 17 99 16"/>
      <path d="M22 9H46M124 9H148M33 15H49M121 15H137"/>
    </g>
    <path fill="url(#leaf)" d="M85 1Q86 9 93 12Q86 15 85 23Q84 15 77 12Q84 9 85 1Z"/>
    <circle cx="85" cy="12" r="2.1" fill="#0E574B"/>
  ''');

  const Illumination(this.viewBox, this.paths);
  final String viewBox, paths;

  Widget art(double width, {bool paper = false}) {
    final bright = paper ? '#A97529' : '#FFF1B9';
    final mid = paper ? '#815927' : '#DFB15F';
    return SvgPicture.string('''
      <svg xmlns="http://www.w3.org/2000/svg" viewBox="$viewBox">
        <defs>
          <linearGradient id="leaf" x1="0%" x2="100%" y1="0%" y2="80%">
            <stop offset="0" stop-color="$bright"/>
            <stop offset=".45" stop-color="$mid"/>
            <stop offset=".7" stop-color="$bright"/>
            <stop offset="1" stop-color="$mid"/>
          </linearGradient>
        </defs>
        $paths
      </svg>''', width: width, excludeFromSemantics: true);
  }
}

class ManuscriptCorners extends StatelessWidget {
  const ManuscriptCorners(
      {super.key, this.paper = false, this.inset = 12, this.size = 47});
  final bool paper;
  final double inset, size;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: Padding(
          padding: EdgeInsets.all(inset),
          child: Stack(children: [
            for (final (i, corner) in [
              Alignment.topLeft,
              Alignment.topRight,
              Alignment.bottomRight,
              Alignment.bottomLeft,
            ].indexed)
              Align(
                  alignment: corner,
                  child: RotatedBox(
                      quarterTurns: i,
                      child: Illumination.corner.art(size, paper: paper))),
          ]),
        ),
      );
}
