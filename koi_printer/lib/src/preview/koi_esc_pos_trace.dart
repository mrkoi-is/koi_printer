part of 'koi_preview_renderer.dart';

/// Requested, single-byte text attributes, not a claim about page pixels.
/// Unknown commands form a barrier: they may recall a stored format or reset
/// modes. ESC @ restores printer defaults, which may be customized.
final class _EscPosTextTrace {
  int? _width;
  int? _height;
  int? _space;
  bool? _bold;
  bool? _strike;
  bool? _reverse;
  bool? _underline;
  int? _thickness;
  String? _font;

  // A mode request is provisional: ESC L and ESC a require line start.
  bool? _page;
  String? _direction;
  String? _align;
  bool? _upsideDown;
  int? _rotation;

  String? apply(String id, int n) {
    String? event;
    final choice = n >= 48 ? n - 48 : n;
    switch (id) {
      case 'ESC L':
        _page = true;
        event = '请求页模式，须在行首';
      case 'ESC S':
        if (_page == true) event = '退出页模式，清除页缓冲';
        _page = false;
      case 'ESC T':
        _direction = const ['从左向右', '从下向上', '从右向左', '从上向下'][choice];
      case 'ESC a':
        _align = const ['左对齐', '居中', '右对齐'][choice];
        event = '标准模式行首有效';
      case 'ESC V':
        _rotation = choice;
      case 'ESC {':
        _upsideDown = n.isOdd;
        event = '标准模式行首有效';
      case 'FF':
      case 'FF (in Page mode)':
      case 'FF (in Standard mode)':
        // All aliases emit the same byte. Its effect depends on current mode.
        event = _page == true ? '打印页缓冲并返回标准模式' : '换页效果取决于设备模式';
        if (_page == true) _page = false;
      case 'ESC FF':
      case 'CAN':
        event = _page == false
            ? '标准模式不执行页操作'
            : id == 'CAN'
            ? '页模式下清除当前区域'
            : '页模式下打印并保留页缓冲';
      case 'ESC !':
        _font = n.isEven ? 'A' : 'B';
        _bold = n & 8 != 0;
        _height = n & 16 == 0 ? 1 : 2;
        _width = n & 32 == 0 ? 1 : 2;
        _underline = n & 128 != 0;
      case 'GS !':
        _width = (n >> 4) + 1;
        _height = (n & 7) + 1;
      case 'ESC E':
        _bold = n.isOdd;
      case 'ESC G':
        _strike = n.isOdd;
      case 'GS B':
        _reverse = n.isOdd;
      case 'ESC -':
        final dots = n >= 48 ? n - 48 : n;
        _underline = dots != 0;
        if (dots != 0) _thickness = dots;
      case 'ESC SP':
        _space = n;
      default:
        _width = _height = _space = _thickness = null;
        _bold = _strike = _reverse = _underline = null;
        _font = null;
        _page = id == 'ESC @' ? false : null;
        _align = _direction = null;
        _rotation = null;
        _upsideDown = null;
        return id == 'ESC @' ? '初始化，恢复设备默认值' : null;
    }
    String flag(bool? enabled) => enabled == true ? '开' : '关';
    return [
      'ESC/POS 单字节排版请求',
      if (_page == true) '页模式',
      if (_page == false &&
          (_align != null ||
              _direction != null ||
              _rotation != null ||
              _upsideDown != null ||
              id == 'ESC S' ||
              event != null))
        '标准模式',
      if (_direction != null) '页方向 $_direction',
      if (_align != null) '标准对齐 $_align',
      if (_rotation != null)
        '标准旋转 ${_rotation == 0
            ? "关"
            : _rotation == 1
            ? "90°"
            : "90°（间距依机型）"}',
      if (_upsideDown != null) '标准倒置${flag(_upsideDown)}',
      if (_page == true &&
          (_align != null || _rotation != null || _upsideDown != null))
        '标准模式设置暂不生效',
      ?event,
      if (_font != null) '字体 $_font',
      if (_width != null) '倍率 $_width×$_height',
      if (_bold != null) '强调${flag(_bold)}',
      if (_strike != null) '双重打印${flag(_strike)}',
      if (_reverse != null) '反色${flag(_reverse)}',
      if (_underline != null) '下划线${flag(_underline)}',
      if (_underline == true && _thickness != null) '$_thickness 点',
      if (_space != null) '右间距 $_space 单位',
    ].join('，');
  }
}
