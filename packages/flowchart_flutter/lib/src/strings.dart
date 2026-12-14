/// Every user-visible string of the package, so a host can translate it.
/// Pass a customized instance to the widgets that take `strings`. The
/// defaults are English.
class FlowchartStrings {
  const FlowchartStrings({
    this.canvasLabel = 'Flowchart canvas',
    this.undo = 'Undo',
    this.redo = 'Redo',
    this.delete = 'Delete',
    this.duplicate = 'Duplicate',
    this.copy = 'Copy',
    this.cut = 'Cut',
    this.paste = 'Paste',
    this.selectAll = 'Select all',
    this.group = 'Group',
    this.ungroup = 'Ungroup',
    this.editText = 'Edit text',
    this.zoomIn = 'Zoom in',
    this.zoomOut = 'Zoom out',
    this.fitToScreen = 'Fit to screen',
    this.actualSize = 'Actual size',
    this.centerOnSelection = 'Center on selection',
    this.snapToGrid = 'Snap to grid',
    this.showGrid = 'Show grid',
    this.panTool = 'Pan tool',
    this.selectTool = 'Select tool',
    this.addStep = 'Add step here',
    this.palette = 'Shapes',
    this.properties = 'Properties',
    this.text = 'Text',
    this.note = 'Note',
    this.type = 'Type',
    this.shape = 'Shape',
    this.fillColor = 'Fill color',
    this.label = 'Label',
    this.condition = 'Condition',
    this.route = 'Connector',
    this.direction = 'Arrows',
    this.lineStyle = 'Line',
    this.title = 'Title',
    this.nothingSelected = 'Nothing selected',
    this.manySelected = 'Several items selected',
    this.defaultColor = 'Default',
    this.nodeTypes = const {
      'start': 'Start',
      'end': 'End',
      'process': 'Process',
      'decision': 'Decision',
      'input': 'Input',
      'output': 'Output',
      'document': 'Document',
      'database': 'Database',
      'subprocess': 'Subprocess',
      'connector': 'Connector',
      'manualOperation': 'Manual operation',
      'annotation': 'Annotation',
    },
  });

  final String canvasLabel;
  final String undo;
  final String redo;
  final String delete;
  final String duplicate;
  final String copy;
  final String cut;
  final String paste;
  final String selectAll;
  final String group;
  final String ungroup;
  final String editText;
  final String zoomIn;
  final String zoomOut;
  final String fitToScreen;
  final String actualSize;
  final String centerOnSelection;
  final String snapToGrid;
  final String showGrid;
  final String panTool;
  final String selectTool;
  final String addStep;
  final String palette;
  final String properties;
  final String text;
  final String note;
  final String type;
  final String shape;
  final String fillColor;
  final String label;
  final String condition;
  final String route;
  final String direction;
  final String lineStyle;
  final String title;
  final String nothingSelected;
  final String manySelected;
  final String defaultColor;

  /// Display names of the built-in node types, by type id.
  final Map<String, String> nodeTypes;

  /// The display name of [type]; the id itself for custom types without one.
  String nodeType(String type) => nodeTypes[type] ?? type;
}
