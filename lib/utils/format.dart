String ar(num value) {
  return value.toString().replaceAllMapped(RegExp(r'[0-9]'), (match) {
    final digit = match.group(0)!.codeUnitAt(0) - 48;
    return String.fromCharCode(0x0660 + digit);
  });
}

/// زخرفة رقم الآية بالأرقام العربية الهندية: ﴿١﴾
String ayahMark(int number) => '﴿${ar(number)}﴾';
