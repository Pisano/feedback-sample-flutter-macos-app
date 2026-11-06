import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:pisano_feedback_desktop_flutter_sdk/pisano_feedback_desktop_flutter_sdk.dart';

import 'descriptions.dart';
import 'dialog_header_style.dart';
import 'dialog_position_label.dart';
import 'event_log_view.dart';
import 'example_logger.dart';
import 'stage_credentials.dart';
import 'success_close_option.dart';
import 'stage_survey.dart';

class FeedbackDemoPage extends StatefulWidget {
  const FeedbackDemoPage({super.key});

  @override
  State<FeedbackDemoPage> createState() => _FeedbackDemoPageState();
}

class _FeedbackDemoPageState extends State<FeedbackDemoPage> {
  final PisanoApiConfig? _apiConfig = stageApiConfig(defaultTargetPlatform);
  late final TextEditingController _codeController = TextEditingController(
    text: _apiConfig?.code ?? '',
  );
  final TextEditingController _languageController = TextEditingController();
  final TextEditingController _externalIdController = TextEditingController();
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _customerEmailController =
      TextEditingController();
  final TextEditingController _nodeIdController = TextEditingController(
    text: stageSampleNodeId,
  );
  final TextEditingController _flowIdController = TextEditingController();
  final List<String> _entries = [];
  DialogHeaderStyle _headerStyle = DialogHeaderStyle.imageAndTitle;
  PisanoDialogPosition _position = PisanoDialogPosition.center;
  bool _closeOnOutsideClick = false;
  bool _closeOnEscape = false;
  bool _resizable = true;
  SuccessCloseOption _successClose = SuccessCloseOption.threeSeconds;
  late PisanoFeedback _pisano = _createPisano();
  late StreamSubscription<PisanoEvent> _events;

  @override
  void initState() {
    super.initState();
    _events = _listen(_pisano);
  }

  PisanoFeedback _createPisano() {
    return PisanoFeedback(
      config: PisanoConfig(
        feedbackUrl: stageFeedbackUrl,
        api: _apiConfig,
        dialogPosition: _position,
        dialogResizable: _resizable,
        header: dialogHeader(_headerStyle),
        barrierDismissible: _closeOnOutsideClick,
        escapeDismissible: _closeOnEscape,
        successCloseDelay: _successClose.delay,
        logger: ExampleLogger(onLine: _append),
      ),
    );
  }

  StreamSubscription<PisanoEvent> _listen(PisanoFeedback pisano) {
    return pisano.events.listen(
      (PisanoEvent event) => _append('event ${describeEvent(event)}'),
    );
  }

  void _reconfigure(VoidCallback change) {
    unawaited(_events.cancel());
    unawaited(_pisano.dispose());
    setState(() {
      change();
      _pisano = _createPisano();
      _events = _listen(_pisano);
    });
  }

  void _selectHeaderStyle(DialogHeaderStyle style) {
    if (style != _headerStyle) {
      _reconfigure(() => _headerStyle = style);
    }
  }

  @override
  void dispose() {
    unawaited(_events.cancel());
    unawaited(_pisano.dispose());
    for (final TextEditingController controller in [
      _codeController,
      _languageController,
      _externalIdController,
      _customerNameController,
      _customerEmailController,
      _nodeIdController,
      _flowIdController,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _append(String line) {
    if (mounted) {
      setState(() => _entries.insert(0, line));
    }
  }

  Future<void> _openFromApi() {
    return _open(
      PisanoSurveyRequest(
        code: _optional(_codeController),
        customer: _customer(),
        language: _optional(_languageController),
      ),
    );
  }

  Future<void> _openByNodeId() {
    return _open(
      PisanoSurveyRequest.node(
        nodeId: _nodeIdController.text,
        flowId: _optional(_flowIdController),
        language: _optional(_languageController),
      ),
    );
  }

  Future<void> _open(PisanoSurveyRequest request) async {
    final PisanoShowResult result = await _pisano.show(
      context,
      request: request,
    );
    _append('result ${describeResult(result)}');
  }

  PisanoCustomer? _customer() {
    final String? externalId = _optional(_externalIdController);
    final String? name = _optional(_customerNameController);
    final String? email = _optional(_customerEmailController);
    if (externalId == null && name == null && email == null) {
      return null;
    }
    return PisanoCustomer(externalId: externalId, name: name, email: email);
  }

  String? _optional(TextEditingController controller) {
    final String text = controller.text.trim();
    return text.isEmpty ? null : text;
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Pisano Feedback Example')),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 376,
              child: ListView(
                padding: const EdgeInsetsDirectional.only(end: 16),
                children: [
                  Text('Dialog header', style: textTheme.titleMedium),
                  const SizedBox(height: 8),
                  SegmentedButton<DialogHeaderStyle>(
                    segments: const [
                      ButtonSegment(
                        value: DialogHeaderStyle.none,
                        label: Text('None'),
                      ),
                      ButtonSegment(
                        value: DialogHeaderStyle.title,
                        label: Text('Title'),
                      ),
                      ButtonSegment(
                        value: DialogHeaderStyle.imageAndTitle,
                        label: Text('Image + title'),
                      ),
                    ],
                    selected: {_headerStyle},
                    showSelectedIcon: false,
                    onSelectionChanged: (Set<DialogHeaderStyle> selection) =>
                        _selectHeaderStyle(selection.first),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<PisanoDialogPosition>(
                    initialValue: _position,
                    decoration: const InputDecoration(
                      labelText: 'Dialog position',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final PisanoDialogPosition position
                          in PisanoDialogPosition.values)
                        DropdownMenuItem(
                          value: position,
                          child: Text(dialogPositionLabel(position)),
                        ),
                    ],
                    onChanged: (PisanoDialogPosition? position) {
                      if (position != null && position != _position) {
                        _reconfigure(() => _position = position);
                      }
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Close on outside click'),
                    value: _closeOnOutsideClick,
                    onChanged: (bool value) =>
                        _reconfigure(() => _closeOnOutsideClick = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Close on Esc'),
                    value: _closeOnEscape,
                    onChanged: (bool value) =>
                        _reconfigure(() => _closeOnEscape = value),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Resizable dialog'),
                    value: _resizable,
                    onChanged: (bool value) =>
                        _reconfigure(() => _resizable = value),
                  ),
                  const SizedBox(height: 8),
                  Text('Close after submit', style: textTheme.titleSmall),
                  const SizedBox(height: 8),
                  SegmentedButton<SuccessCloseOption>(
                    segments: [
                      for (final SuccessCloseOption option
                          in SuccessCloseOption.values)
                        ButtonSegment(value: option, label: Text(option.label)),
                    ],
                    selected: {_successClose},
                    showSelectedIcon: false,
                    onSelectionChanged: (Set<SuccessCloseOption> selection) =>
                        _reconfigure(() => _successClose = selection.first),
                  ),
                  const SizedBox(height: 24),
                  _field(_languageController, 'Language (optional)'),
                  const SizedBox(height: 24),
                  Text('From the Pisano API', style: textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (_apiConfig == null) ...[
                    Text(
                      'Run with --dart-define-from-file=pisano_credentials.json '
                      'to use the API.',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                  ],
                  _field(_codeController, 'Channel code'),
                  const SizedBox(height: 12),
                  _field(_externalIdController, 'Customer external id'),
                  const SizedBox(height: 12),
                  _field(_customerNameController, 'Customer name'),
                  const SizedBox(height: 12),
                  _field(_customerEmailController, 'Customer email'),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton(
                      onPressed: _apiConfig == null ? null : _openFromApi,
                      child: const Text('Open feedback'),
                    ),
                  ),
                  const SizedBox(height: 32),
                  Text('By node id', style: textTheme.titleMedium),
                  const SizedBox(height: 8),
                  _field(_nodeIdController, 'Node id'),
                  const SizedBox(height: 12),
                  _field(_flowIdController, 'Flow id (optional)'),
                  const SizedBox(height: 16),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                      onPressed: _openByNodeId,
                      child: const Text('Open by node id'),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Events', style: textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Expanded(child: EventLogView(entries: _entries)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }
}
