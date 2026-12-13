/// Checks the supplied GS1 modulo-10 check digit of a digit-only barcode.
bool koiGs1CheckDigitMatches(String data) {
  var sum = 0;
  for (
    var index = data.length - 2, weight = 3;
    index >= 0;
    index--, weight = 4 - weight
  ) {
    sum += (data.codeUnitAt(index) - 0x30) * weight;
  }
  return (10 - sum % 10) % 10 == data.codeUnitAt(data.length - 1) - 0x30;
}
