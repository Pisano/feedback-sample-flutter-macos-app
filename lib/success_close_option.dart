enum SuccessCloseOption {
  never('Never', null),
  now('Now', Duration.zero),
  threeSeconds('3 s', Duration(seconds: 3)),
  tenSeconds('10 s', Duration(seconds: 10));

  const SuccessCloseOption(this.label, this.delay);

  final String label;
  final Duration? delay;
}
