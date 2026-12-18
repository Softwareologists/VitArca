import 'package:vitarca/core/normalization/loinc_knowledge_base.dart';

/// Codes of four LOINC terms that all name the made-up test "Quorbium", so
/// the resolver suggests the first three and keeps the fourth for the AI.
const quorbiumCodes = ['91-0', '92-0', '93-0', '94-0'];

LoincKnowledgeBase quorbiumKb() => LoincKnowledgeBase.parseTsv(
  '#LOINC\t2.83\n'
  'LOINC_NUM\tCOMPONENT\tSYSTEM\tSCALE_TYP\tCLASS\tSHORTNAME\t'
  'LONG_COMMON_NAME\tRELATEDNAMES2\tEXAMPLE_UCUM_UNITS\tCOMMON_TEST_RANK\n'
  '${[for (final code in quorbiumCodes) '$code\tQuorbium\tSer/Plas\tQn\tCHEM\tQb $code SerPl\tQuorbium $code in Serum\t\tug/dL\t0'].join('\n')}\n',
);
