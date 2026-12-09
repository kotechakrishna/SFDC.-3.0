// Tests for NpdRfqStatusService: request building, response parsing (every CPI shape), failure handling, row matching.
// No Opportunity data is needed: the service does no business-data DML; Opportunities are built in memory.
@IsTest
private class NpdRfqStatusServiceTest {
  private static final String PGP = 'PGP-0000123-2026';

  // ---------------------------------------------------------------- helpers

  private static List<NpdRfqStatusWrapper.FilterItem> filters(String rfq) {
    NpdRfqStatusWrapper.FilterItem item = new NpdRfqStatusWrapper.FilterItem();
    item.RFQ_ID = rfq;
    return new List<NpdRfqStatusWrapper.FilterItem>{ item };
  }

  private static NpdRfqStatusWrapper.Result fetch(
    NpdRfqStatusTestData.RfqMock mock
  ) {
    Test.setMock(HttpCalloutMock.class, mock);
    Test.startTest();
    NpdRfqStatusWrapper.Result result = NpdRfqStatusService.fetchStatus(
      filters('2025030001')
    );
    Test.stopTest();
    return result;
  }

  private static NpdRfqStatusWrapper.Result fetch(Integer status, String body) {
    return fetch(new NpdRfqStatusTestData.RfqMock(status, body));
  }

  private static NpdRfqStatusWrapper.Result fetchOk(String body) {
    return fetch(200, body);
  }

  private static NpdRfqStatusWrapper.RfqStatus rfq(String id) {
    NpdRfqStatusWrapper.RfqStatus r = new NpdRfqStatusWrapper.RfqStatus();
    r.RFQ_ID = id;
    return r;
  }

  private static NpdRfqStatusWrapper.Result resultWith(
    List<NpdRfqStatusWrapper.RfqStatus> rows
  ) {
    NpdRfqStatusWrapper.Result r = new NpdRfqStatusWrapper.Result();
    r.rfqs = rows;
    return r;
  }

  // ---------------------------------------------------------------- request

  @IsTest
  static void buildFilterTrimsRfqAndSendsOrgAndDivision() {
    Opportunity opp = NpdRfqStatusTestData.inMemoryOpp(
      PGP,
      '  0000100234 ',
      ' 1100 ',
      ' 00 '
    );

    NpdRfqStatusWrapper.FilterItem item = NpdRfqStatusService.buildFilter(opp);

    Assert.areEqual('0000100234', item.RFQ_ID, 'RFQ_ID is trimmed');
    Assert.areEqual('1100', item.SALES_ORG, 'SALES_ORG is trimmed');
    Assert.areEqual('00', item.DIVISION, 'DIVISION is trimmed');
  }

  @IsTest
  static void requestBodyHasFilterItemWithTrimmedRfqAndNoNullKeys() {
    Opportunity opp = NpdRfqStatusTestData.inMemoryOpp(
      PGP,
      ' 2025030008 ',
      '1100',
      '00'
    );

    String body = NpdRfqStatusService.buildRequestBody(
      new List<NpdRfqStatusWrapper.FilterItem>{
        NpdRfqStatusService.buildFilter(opp)
      }
    );

    Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(
      body
    );
    Assert.areEqual(1, root.size(), 'Only IT_FILTER is sent: ' + body);
    List<Object> items = (List<Object>) ((Map<String, Object>) root.get(
        'IT_FILTER'
      ))
      .get('item');
    Assert.areEqual(1, items.size(), 'One IT_FILTER item');
    Map<String, Object> filterRow = (Map<String, Object>) items[0];
    Assert.areEqual('2025030008', filterRow.get('RFQ_ID'));
    Assert.areEqual('1100', filterRow.get('SALES_ORG'));
    Assert.areEqual('00', filterRow.get('DIVISION'));
    Assert.isFalse(body.contains('null'), 'No null keys: ' + body);
  }

  @IsTest
  static void buildFilterOmitsBlankSalesOrgAndDivision() {
    Opportunity opp = NpdRfqStatusTestData.inMemoryOpp(
      PGP,
      '2025030008',
      null,
      '   '
    );

    String body = NpdRfqStatusService.buildRequestBody(
      new List<NpdRfqStatusWrapper.FilterItem>{
        NpdRfqStatusService.buildFilter(opp)
      }
    );

    Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(
      body
    );
    List<Object> items = (List<Object>) ((Map<String, Object>) root.get(
        'IT_FILTER'
      ))
      .get('item');
    Map<String, Object> filterRow = (Map<String, Object>) items[0];
    Assert.areEqual(
      1,
      filterRow.size(),
      'Only RFQ_ID is sent when Sales Org and Division are blank: ' + body
    );
    Assert.areEqual('2025030008', filterRow.get('RFQ_ID'));
  }

  @IsTest
  static void buildFilterWithoutRfqNumberHasNullRfqId() {
    Opportunity opp = NpdRfqStatusTestData.inMemoryOpp(PGP, null, '1100', '00');

    NpdRfqStatusWrapper.FilterItem item = NpdRfqStatusService.buildFilter(opp);

    Assert.isNull(item.RFQ_ID, 'No RFQ number -> RFQ_ID stays null');
  }

  @IsTest
  static void fetchStatusSendsBearerTokenJsonAndRfqStatusEndpoint() {
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      NpdRfqStatusTestData.okBody(new List<Map<String, Object>>())
    );

    NpdRfqStatusWrapper.Result result = fetch(mock);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual(1, mock.apiCalls, 'Exactly one status call');
    Assert.isTrue(
      mock.lastEndpoint.contains('callout:SAP_Endpoint/http/SFDC/RFQ_Create_Update'),
      'Endpoint comes from API_Endpoint__mdt RFQ_Status: ' + mock.lastEndpoint
    );
    Assert.areEqual('Bearer test_access_token', mock.lastAuthorization);
    Assert.areEqual('application/json', mock.lastContentType);
    Assert.isTrue(
      mock.lastBody.contains('"RFQ_ID":"2025030001"'),
      'Body carries the filter: ' + mock.lastBody
    );
  }

  @IsTest
  static void blankFilterListReturns400WithoutCallout() {
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      '{}'
    );
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    NpdRfqStatusWrapper.Result nullList = NpdRfqStatusService.fetchStatus(null);
    NpdRfqStatusWrapper.Result emptyList = NpdRfqStatusService.fetchStatus(
      new List<NpdRfqStatusWrapper.FilterItem>()
    );
    Test.stopTest();

    Assert.areEqual(400, nullList.statusCode, 'null list');
    Assert.areEqual(400, emptyList.statusCode, 'empty list');
    Assert.isTrue(emptyList.rfqs.isEmpty(), 'rfqs is never null');
    Assert.areEqual(0, mock.tokenCalls + mock.apiCalls, 'No callout is made');
  }

  // ---------------------------------------------------------------- responses: shapes

  @IsTest
  static void arraysHappyPathReturnsRowsAndFeasibilities() {
    String body =
      '{"ET_RETURN":{"item":[{"TYPE":"S","MESSAGE":"2 RFQs found"}]},' +
      '"ET_RFQ_STATUS":{"item":[' +
      '{"RFQ_ID":"2025030001","RFQ_STATUS":"Feasibility in Progress","FEASIBILITY":{"item":[' +
      '{"FEASB":"1","FEASB_STATUS":"In Progress"},{"FEASB":"2","FEASB_STATUS":"Completed"}]}},' +
      '{"RFQ_ID":"2025030002","RFQ_STATUS":"Business Awarded","FEASIBILITY":{"item":[' +
      '{"FEASB":"1","FEASB_STATUS":"Completed"}]}}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(200, result.statusCode);
    Assert.isNull(result.message, 'No error message on success');
    Assert.areEqual('S', result.returnType);
    Assert.areEqual('2 RFQs found', result.returnMessage);
    Assert.areEqual(2, result.rfqs.size());
    Assert.areEqual('2025030001', result.rfqs[0].RFQ_ID);
    Assert.areEqual(
      'Feasibility in Progress',
      result.rfqs[0].RFQ_STATUS,
      'Status fields carry the text'
    );
    Assert.areEqual(2, result.rfqs[0].FEASIBILITY.item.size());
    Assert.areEqual(
      'Completed',
      result.rfqs[0].FEASIBILITY.item[1].FEASB_STATUS
    );
    Assert.areEqual(1, result.rfqs[1].FEASIBILITY.item.size());
  }

  // ---------------------------------------------------------------- responses: FEAS_STATUS (WSDL) -> FEASB_STATUS (CPI)

  @IsTest
  static void wsdlFeasStatusOnlyIsRenamedToFeasbStatus() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","FEASIBILITY":{"item":[' +
      '{"FEASB":"1","FEAS_STATUS":"Completed"}]}}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(
      200,
      result.statusCode,
      'Parsed without error: ' + result.message
    );
    Assert.areEqual(
      'Completed',
      result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS,
      'FEAS_STATUS fills FEASB_STATUS'
    );
  }

  @IsTest
  static void feasbStatusIsKeptWhenBothNamesArePresent() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","FEASIBILITY":{"item":[' +
      '{"FEASB":"1","FEAS_STATUS":"Old","FEASB_STATUS":"Completed"}]}}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual(
      'Completed',
      result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS,
      'The CPI name wins'
    );
  }

  @IsTest
  static void wsdlFeasStatusIsRenamedInEveryFeasibilityOfAnArray() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","FEASIBILITY":{"item":[' +
      '{"FEASB":"1","FEAS_STATUS":"Completed"},{"FEASB":"2","FEAS_STATUS":"In Progress"}]}}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(
      'Completed',
      result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS
    );
    Assert.areEqual(
      'In Progress',
      result.rfqs[0].FEASIBILITY.item[1].FEASB_STATUS
    );
  }

  @IsTest
  static void wsdlFeasStatusInASingleObjectFeasibilityIsRenamed() {
    String body =
      '{"ET_RFQ_STATUS":{"item":{"RFQ_ID":"2025030001","FEASIBILITY":{"item":' +
      '{"FEASB":"1","FEAS_STATUS":"Completed"}}}}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(1, result.rfqs[0].FEASIBILITY.item.size());
    Assert.areEqual(
      'Completed',
      result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS
    );
  }

  @IsTest
  static void numericWsdlFeasStatusBecomesAStringFeasbStatus() {
    String body = '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","FEASIBILITY":{"item":[{"FEASB":"1","FEAS_STATUS":2}]}}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(
      200,
      result.statusCode,
      'Parsed without error: ' + result.message
    );
    Assert.areEqual('2', result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS);
  }

  @IsTest
  static void singleObjectItemIsAcceptedForEveryTable() {
    String body =
      '{"ET_RETURN":{"item":{"TYPE":"S","MESSAGE":"One RFQ"}},' +
      '"ET_RFQ_STATUS":{"item":{"RFQ_ID":"2025030001","RFQ_STATUS":"1","FEASIBILITY":{"item":{"FEASB":"7"}}}}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('S', result.returnType);
    Assert.areEqual('One RFQ', result.returnMessage);
    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual(1, result.rfqs[0].FEASIBILITY.item.size());
    Assert.areEqual('7', result.rfqs[0].FEASIBILITY.item[0].FEASB);
  }

  @IsTest
  static void emptyStringRfqStatusTableGivesNoRows() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":{"item":[{"TYPE":"I","MESSAGE":"No opportunity found"}]},"ET_RFQ_STATUS":""}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(
      result.rfqs.isEmpty(),
      'Empty ET_RFQ_STATUS string -> no rows'
    );
    Assert.areEqual('I', result.returnType, 'ET_RETURN is still read');
  }

  @IsTest
  static void nullRfqStatusTableGivesNoRows() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":{"item":[{"TYPE":"I","MESSAGE":"No opportunity found"}]},"ET_RFQ_STATUS":null}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty(), 'null ET_RFQ_STATUS -> no rows');
  }

  @IsTest
  static void emptyStringFeasibilityTableKeepsTheRfqRow() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","RFQ_STATUS":"1","FEASIBILITY":""}]}}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual(1, result.rfqs.size());
    Assert.isNull(
      result.rfqs[0].FEASIBILITY,
      'Empty FEASIBILITY string -> no feasibility table'
    );
  }

  @IsTest
  static void nullFeasibilityTableKeepsTheRfqRow() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","RFQ_STATUS":"1","FEASIBILITY":null}]}}'
    );

    Assert.areEqual(1, result.rfqs.size());
    Assert.isNull(
      result.rfqs[0].FEASIBILITY,
      'null FEASIBILITY -> no feasibility table'
    );
  }

  @IsTest
  static void emptyStringReturnTableLeavesReturnTypeBlank() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":"","ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","RFQ_STATUS":"1"}]}}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isNull(result.returnType, 'Empty ET_RETURN -> no return type');
    Assert.areEqual(1, result.rfqs.size());
  }

  @IsTest
  static void nullReturnTableLeavesReturnTypeBlank() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":null,"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","RFQ_STATUS":"1"}]}}'
    );

    Assert.isNull(result.returnType, 'null ET_RETURN -> no return type');
    Assert.areEqual(1, result.rfqs.size());
  }

  @IsTest
  static void allTablesEmptyGivesAnEmptySuccessfulResult() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":"","ET_RFQ_STATUS":"","FEASIBILITY":""}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.isNull(result.returnType);
  }

  @IsTest
  static void allTablesNullGivesAnEmptySuccessfulResult() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":null,"ET_RFQ_STATUS":null,"FEASIBILITY":null}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.isNull(result.returnType);
  }

  @IsTest
  static void tablesAsBareArraysAreAccepted() {
    String body =
      '{"ET_RETURN":[{"TYPE":"S","MESSAGE":"ok"}],' +
      '"ET_RFQ_STATUS":[{"RFQ_ID":"2025030001","RFQ_STATUS":"1","FEASIBILITY":[{"FEASB":"1"},{"FEASB":"2"}]}]}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('S', result.returnType);
    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual(2, result.rfqs[0].FEASIBILITY.item.size());
  }

  @IsTest
  static void itemEmptyStringGivesNoRows() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":{"item":""},"ET_RFQ_STATUS":{"item":""}}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.isNull(result.returnType);
  }

  @IsTest
  static void itemNullGivesNoRows() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":{"item":null},"ET_RFQ_STATUS":{"item":null}}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.isNull(result.returnType);
  }

  @IsTest
  static void rootWrappedInRfcResponseElementIsUnwrapped() {
    String innerBody = NpdRfqStatusTestData.okBody(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row('2025030001', 'Feasibility in Progress', null)
      }
    );

    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ZGBSDFM_SFDC_RFQ_STATUSResponse":' + innerBody + '}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('S', result.returnType);
    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual('Feasibility in Progress', result.rfqs[0].RFQ_STATUS);
  }

  @IsTest
  static void rootWrappedWithNamespacePrefixIsUnwrapped() {
    String innerBody = NpdRfqStatusTestData.okBody(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row('2025030001', 'Feasibility in Progress', null)
      }
    );

    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"n0:ZGBSDFM_SFDC_RFQ_STATUSResponse":' + innerBody + '}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual('2025030001', result.rfqs[0].RFQ_ID);
  }

  // CPI reply for test RFQ 2025030008 as received on 2026-11-17: "root" wrapper, the RFQ row merged into the
  // ET_RETURN row, no ET_RFQ_STATUS, feasibility table spelled FEASIBIITY and sent as an empty string.
  private static final String CPI_MERGED_BODY =
    '{"root":{"ET_RETURN":{"item":[{"TYPE":"S","ID":"","NUMBER":"000","LOG_NO":"","LOG_MSG_NO":"000000",' +
    '"MESSAGE_V1":"","MESSAGE_V2":"","MESSAGE_V3":"","MESSAGE_V4":"","PARAMETER":"","ROW":"0","FIELD":"",' +
    '"SYSTEM":"","OPP_NAME":"","OPP_CODE":"PGP-0001506-2025","RFQ_ID":"2025030008","RFQ_STATUS":"Initial",' +
    '"DRAW_REQ":"","DRAW_DMS":"","DECO_REQ":"Y","SAMPLE_REQ_YN":"N",' +
    '"MESSAGE":"No feasibility created yet for this RFQ","FEASIBIITY":""}]}}}';

  @IsTest
  static void cpiReplyWithRfqRowMergedIntoEtReturnIsParsed() {
    NpdRfqStatusWrapper.Result result = fetchOk(CPI_MERGED_BODY);

    Assert.areEqual(200, result.statusCode);
    Assert.isNull(result.message);
    Assert.areEqual('S', result.returnType);
    Assert.isNull(
      result.returnMessage,
      'MESSAGE belongs to the RFQ row, not to ET_RETURN'
    );
    Assert.areEqual(1, result.rfqs.size());
    NpdRfqStatusWrapper.RfqStatus row = result.rfqs[0];
    Assert.areEqual('2025030008', row.RFQ_ID);
    Assert.areEqual('Initial', row.RFQ_STATUS);
    Assert.areEqual('PGP-0001506-2025', row.OPP_CODE);
    Assert.areEqual('', row.OPP_NAME);
    Assert.areEqual('Y', row.DECO_REQ);
    Assert.areEqual('N', row.SAMPLE_REQ_YN);
    Assert.areEqual('No feasibility created yet for this RFQ', row.MESSAGE);
    Assert.isNull(row.FEASIBILITY, 'empty FEASIBIITY -> no feasibility table');
    Assert.areEqual(
      row,
      NpdRfqStatusService.findRow(result, '2025030008'),
      'the lifted row is found by RFQ number'
    );
  }

  @IsTest
  static void mergedRowWithMisspelledFeasibilityTableKeepsItsFeasibilities() {
    String body =
      '{"root":{"ET_RETURN":{"item":{"TYPE":"S","RFQ_ID":"2025030008","RFQ_STATUS":"Initial",' +
      '"FEASIBIITY":{"item":[{"FEASB":"1","FEASB_STATUS":"In Progress"},{"FEASB":"2","FEAS_STATUS":"Completed"}]}}}}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual(2, result.rfqs[0].FEASIBILITY.item.size());
    Assert.areEqual(
      'In Progress',
      result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS
    );
    Assert.areEqual(
      'Completed',
      result.rfqs[0].FEASIBILITY.item[1].FEASB_STATUS
    );
  }

  @IsTest
  static void feasibilityRowObjectWithoutItemIsReadAsOneRow() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001",' +
      '"FEASIBIITY":{"FEASB":"7","FEASB_STATUS":"In Progress"}}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(1, result.rfqs[0].FEASIBILITY.item.size());
    Assert.areEqual('7', result.rfqs[0].FEASIBILITY.item[0].FEASB);
  }

  @IsTest
  static void feasibilityListOfItemObjectsIsFlattened() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001",' +
      '"FEASIBILITY":[{"item":{"FEASB":"1"}},{"item":{"FEASB":"2"}}]}]}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(2, result.rfqs[0].FEASIBILITY.item.size());
    Assert.areEqual('2', result.rfqs[0].FEASIBILITY.item[1].FEASB);
  }

  @IsTest
  static void etReturnRowWithoutRfqIdIsNotReadAsRfqRow() {
    // SAP "nothing found" reply: ET_RETURN only, no RFQ fields
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"root":{"ET_RETURN":{"item":[{"TYPE":"I","MESSAGE":"RFQ details not found in SAP","ROW":"0"}]}}}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.areEqual('I', result.returnType);
    Assert.areEqual('RFQ details not found in SAP', result.returnMessage);
  }

  @IsTest
  static void separateEtRfqStatusWinsOverEtReturnRfqFields() {
    String body =
      '{"root":{"ET_RETURN":{"item":[{"TYPE":"S","MESSAGE":"1 opportunity records returned","RFQ_ID":"2025030001"}]},' +
      '"ET_RFQ_STATUS":{"item":[{"RFQ_ID":"2025030001","RFQ_STATUS":"Initial","MESSAGE":"Row message"}]}}}';

    NpdRfqStatusWrapper.Result result = fetchOk(body);

    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual('Row message', result.rfqs[0].MESSAGE);
    Assert.areEqual('1 opportunity records returned', result.returnMessage);
  }

  @IsTest
  static void rootAroundRfcResponseElementIsUnwrapped() {
    String innerBody = NpdRfqStatusTestData.okBody(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row('2025030001', 'Initial', null)
      }
    );

    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"root":{"ZGBSDFM_SFDC_RFQ_STATUSResponse":' + innerBody + '}}'
    );

    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual('Initial', result.rfqs[0].RFQ_STATUS);
  }

  @IsTest
  static void doubleEncodedJsonStringIsParsed() {
    String innerBody = NpdRfqStatusTestData.okBody(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row('2025030001', 'Business Awarded', null)
      }
    );

    NpdRfqStatusWrapper.Result result = fetchOk(JSON.serialize(innerBody));

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual('Business Awarded', result.rfqs[0].RFQ_STATUS);
  }

  @IsTest
  static void doubleEncodedBlankStringGivesEmptyResult() {
    NpdRfqStatusWrapper.Result result = fetchOk('"   "');

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
  }

  @IsTest
  static void jsonNullBodyGivesEmptyResult() {
    NpdRfqStatusWrapper.Result result = fetchOk('null');

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
  }

  @IsTest
  static void blankBodyGivesEmptySuccessfulResult() {
    NpdRfqStatusWrapper.Result emptyBody = fetchOk('');
    Assert.areEqual(200, emptyBody.statusCode);
    Assert.isTrue(emptyBody.rfqs.isEmpty());
    Assert.isNull(emptyBody.message);
  }

  @IsTest
  static void whitespaceBodyGivesEmptySuccessfulResult() {
    NpdRfqStatusWrapper.Result result = fetchOk('   ');

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
  }

  // ---------------------------------------------------------------- responses: ROW and scalars

  @IsTest
  static void rowNumericTextBecomesInteger() {
    NpdRfqStatusWrapper.RfqStatusResponse parsed = NpdRfqStatusService.parseResponse(
      '{"ET_RETURN":{"item":[{"TYPE":"E","ROW":"1"}]}}'
    );

    Assert.areEqual(1, parsed.ET_RETURN.item[0].ROW);
  }

  @IsTest
  static void rowEmptyTextIsDropped() {
    NpdRfqStatusWrapper.RfqStatusResponse parsed = NpdRfqStatusService.parseResponse(
      '{"ET_RETURN":{"item":[{"TYPE":"E","ROW":""}]}}'
    );

    Assert.isNull(parsed.ET_RETURN.item[0].ROW);
    Assert.areEqual(
      'E',
      parsed.ET_RETURN.item[0].TYPE,
      'The rest of the row survives'
    );
  }

  @IsTest
  static void rowNonNumericTextIsDropped() {
    NpdRfqStatusWrapper.RfqStatusResponse parsed = NpdRfqStatusService.parseResponse(
      '{"ET_RETURN":{"item":[{"TYPE":"E","ROW":"x"}]}}'
    );

    Assert.isNull(parsed.ET_RETURN.item[0].ROW);
  }

  @IsTest
  static void rowJsonNumberIsKept() {
    NpdRfqStatusWrapper.RfqStatusResponse parsed = NpdRfqStatusService.parseResponse(
      '{"ET_RETURN":{"item":[{"TYPE":"E","ROW":3}]}}'
    );

    Assert.areEqual(3, parsed.ET_RETURN.item[0].ROW);
  }

  @IsTest
  static void numericAndBooleanScalarsBecomeStrings() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RFQ_STATUS":{"item":[{"RFQ_ID":2025030001,"RFQ_STATUS":1,"DRAW_REQ":true,' +
      '"FEASIBILITY":{"item":[{"FEASB":5,"FEASB_STATUS":2}]}}]}}'
    );

    Assert.areEqual(
      200,
      result.statusCode,
      'Parsed without error: ' + result.message
    );
    Assert.areEqual('2025030001', result.rfqs[0].RFQ_ID);
    Assert.areEqual('1', result.rfqs[0].RFQ_STATUS);
    Assert.areEqual('true', result.rfqs[0].DRAW_REQ);
    Assert.areEqual('5', result.rfqs[0].FEASIBILITY.item[0].FEASB);
    Assert.areEqual('2', result.rfqs[0].FEASIBILITY.item[0].FEASB_STATUS);
  }

  @IsTest
  static void returnTypeIIsExposed() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":{"item":[{"TYPE":"I","MESSAGE":"No opportunity found"}]},"ET_RFQ_STATUS":{"item":[]}}'
    );

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('I', result.returnType);
    Assert.areEqual('No opportunity found', result.returnMessage);
    Assert.isTrue(result.rfqs.isEmpty());
  }

  @IsTest
  static void returnTypeEIsExposed() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '{"ET_RETURN":{"item":[{"TYPE":"E","MESSAGE":"No search value given"}]}}'
    );

    Assert.areEqual(
      200,
      result.statusCode,
      'SAP-level errors still arrive with HTTP 200'
    );
    Assert.areEqual('E', result.returnType);
    Assert.areEqual('No search value given', result.returnMessage);
  }

  // ---------------------------------------------------------------- responses: failures

  @IsTest
  static void malformedJsonReturns500AndLogsParseFailure() {
    NpdRfqStatusWrapper.Result result = fetchOk('{"ET_RETURN": ');

    Assert.areEqual(500, result.statusCode);
    Assert.isTrue(
      result.message.startsWith(
        'Error: Failed to parse SAP RFQ status response.'
      ),
      result.message
    );
    Assert.isTrue(result.rfqs.isEmpty());
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusService');
    Assert.areEqual(1, logs.size(), 'One Error_Log__c row');
    Assert.areEqual('parseResponse', logs[0].MethodName__c);
    Assert.isTrue(
      logs[0].ErrorMessage__c.contains('HTTP 200, response body length 14'),
      logs[0].ErrorMessage__c
    );
  }

  @IsTest
  static void xmlBodyReturns500AndLogsParseFailure() {
    NpdRfqStatusWrapper.Result result = fetchOk(
      '<?xml version="1.0"?><Response><ET_RETURN/></Response>'
    );

    Assert.areEqual(500, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.areEqual(
      1,
      NpdRfqStatusTestData.logs('NpdRfqStatusService').size(),
      'One Error_Log__c row'
    );
  }

  @IsTest
  static void jsonArrayRootReturns500AndLogsWithoutTheBody() {
    NpdRfqStatusWrapper.Result result = fetchOk('[{"SECRETMARK":1}]');

    Assert.areEqual(500, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusService');
    Assert.areEqual(1, logs.size(), 'One Error_Log__c row');
    Assert.areEqual('parseResponse', logs[0].MethodName__c);
    Assert.isFalse(
      logs[0].ErrorMessage__c.contains('SECRETMARK'),
      'The raw body is never logged'
    );
  }

  @IsTest
  static void nonOkStatusWithBodyIsReportedAndLogsOnlyStatusAndLength() {
    String body = 'upstream down SECRETMARK';

    NpdRfqStatusWrapper.Result result = fetch(503, body);

    Assert.areEqual(503, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty());
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusService');
    Assert.areEqual(1, logs.size());
    Assert.areEqual('fetchStatus', logs[0].MethodName__c);
    Assert.areEqual('HTTP 503', logs[0].ExceptionType__c);
    Assert.areEqual(
      'SAP RFQ status call failed: HTTP 503, response body length ' +
      body.length(),
      logs[0].ErrorMessage__c,
      'Status and body length only, never the body'
    );
  }

  @IsTest
  static void nonOkStatusWithoutBodyHasAMessageAndLogsLengthZero() {
    NpdRfqStatusWrapper.Result result = fetch(500, '');

    Assert.areEqual(500, result.statusCode);
    Assert.isNotNull(result.message, 'A message is always returned');
    Assert.isTrue(result.rfqs.isEmpty());
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusService');
    Assert.areEqual(1, logs.size());
    Assert.areEqual(
      'SAP RFQ status call failed: HTTP 500, response body length 0',
      logs[0].ErrorMessage__c
    );
  }

  @IsTest
  static void tokenFailureReturns401WithoutStatusCall() {
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      '{}'
    );
    mock.tokenStatus = 401;
    mock.tokenBody = '{"error":"unauthorized"}';

    NpdRfqStatusWrapper.Result result = fetch(mock);

    Assert.areEqual(401, result.statusCode);
    Assert.areEqual('Error getting access to SAP', result.message);
    Assert.areEqual(0, mock.apiCalls, 'No status call without a token');
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusService');
    Assert.areEqual(1, logs.size());
    Assert.areEqual('AccessToken', logs[0].ExceptionType__c);
  }

  @IsTest
  static void calloutExceptionReturns500AndIsLogged() {
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      '{}'
    );
    mock.throwOnApi = true;

    NpdRfqStatusWrapper.Result result = fetch(mock);

    Assert.areEqual(500, result.statusCode);
    Assert.isTrue(result.message.contains('Read timed out'), result.message);
    Assert.isTrue(result.rfqs.isEmpty());
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusService');
    Assert.areEqual(1, logs.size());
    Assert.isTrue(
      logs[0].ExceptionType__c.endsWith('CalloutException'),
      logs[0].ExceptionType__c
    );
  }

  // ---------------------------------------------------------------- findRow

  @IsTest
  static void findRowIgnoresLeadingZerosOnTheRowSide() {
    NpdRfqStatusWrapper.Result result = resultWith(
      new List<NpdRfqStatusWrapper.RfqStatus>{
        rfq('0000100234'),
        rfq('0000100999')
      }
    );

    NpdRfqStatusWrapper.RfqStatus found = NpdRfqStatusService.findRow(
      result,
      '100234'
    );

    Assert.isNotNull(found);
    Assert.areEqual('0000100234', found.RFQ_ID);
  }

  @IsTest
  static void findRowIgnoresLeadingZerosOnTheWantedSide() {
    NpdRfqStatusWrapper.Result result = resultWith(
      new List<NpdRfqStatusWrapper.RfqStatus>{ rfq('100234'), rfq('100999') }
    );

    NpdRfqStatusWrapper.RfqStatus found = NpdRfqStatusService.findRow(
      result,
      ' 0000100234 '
    );

    Assert.isNotNull(found);
    Assert.areEqual('100234', found.RFQ_ID);
  }

  @IsTest
  static void findRowReturnsNullWithoutMatch() {
    NpdRfqStatusWrapper.Result result = resultWith(
      new List<NpdRfqStatusWrapper.RfqStatus>{ rfq('0000100999') }
    );

    Assert.isNull(NpdRfqStatusService.findRow(result, '100234'));
  }

  @IsTest
  static void findRowIsNullSafe() {
    Assert.isNull(NpdRfqStatusService.findRow(null, '100234'), 'null result');
    Assert.isNull(
      NpdRfqStatusService.findRow(new NpdRfqStatusWrapper.Result(), '100234'),
      'null rfqs'
    );
    Assert.isNull(
      NpdRfqStatusService.findRow(
        resultWith(new List<NpdRfqStatusWrapper.RfqStatus>{ rfq('100234') }),
        null
      ),
      'null number'
    );
    Assert.isNull(
      NpdRfqStatusService.findRow(
        resultWith(new List<NpdRfqStatusWrapper.RfqStatus>{ rfq('100234') }),
        '0000'
      ),
      'number of only zeros'
    );
  }

  @IsTest
  static void findRowSkipsBlankRfqIdRowsAndNullRows() {
    NpdRfqStatusWrapper.Result result = resultWith(
      new List<NpdRfqStatusWrapper.RfqStatus>{
        null,
        rfq(null),
        rfq('  '),
        rfq('0000100234')
      }
    );

    NpdRfqStatusWrapper.RfqStatus found = NpdRfqStatusService.findRow(
      result,
      '100234'
    );

    Assert.isNotNull(found);
    Assert.areEqual('0000100234', found.RFQ_ID);
    Assert.isNull(
      NpdRfqStatusService.findRow(
        resultWith(new List<NpdRfqStatusWrapper.RfqStatus>{ rfq(null) }),
        '100234'
      ),
      'blank RFQ_ID never matches'
    );
  }

  // ---------------------------------------------------------------- belongsToOpportunity

  // SAP keys: OPP_CODE = Opportunity record Id, OPP_NAME = PGP number (as NdpTransformer sends them)
  private static final Id OPP_ID = Id.valueOf('006000000000001');
  // Record Id of an Opportunity in another org (returned by CPI for test RFQ 2025030010)
  private static final String OTHER_ORG_OPP_ID = '006F700000IGvDtIAL';

  private static Opportunity oppWithId(String pgpNumber) {
    Opportunity o = NpdRfqStatusTestData.inMemoryOpp(
      pgpNumber,
      '2025030001',
      null,
      null
    );
    o.Id = OPP_ID;
    return o;
  }

  private static Boolean belongs(String oppCode, String oppName, String pgp) {
    NpdRfqStatusWrapper.RfqStatus row = rfq('2025030001');
    row.OPP_CODE = oppCode;
    row.OPP_NAME = oppName;
    return NpdRfqStatusService.belongsToOpportunity(row, oppWithId(pgp));
  }

  @IsTest
  static void rowBelongsWhenOppCodeIsTheRecordIdAndOppNameThePgpNumber() {
    Assert.isTrue(
      belongs(String.valueOf(OPP_ID), ' pgp-0000123-2026 ', PGP),
      '18-character record Id + PGP number (case and spaces ignored)'
    );
    Assert.isTrue(
      belongs(' ' + String.valueOf(OPP_ID).left(15) + ' ', PGP, PGP),
      '15-character record Id'
    );
  }

  @IsTest
  static void rowBelongsWhenOnlyOneKeyIsFilledAndMatches() {
    Assert.isTrue(belongs(String.valueOf(OPP_ID), null, PGP), 'record Id only');
    Assert.isTrue(belongs(' ', PGP, PGP), 'PGP number only');
  }

  @IsTest
  static void rowBelongsWhenCodeAndNameAreBothBlank() {
    Assert.isTrue(belongs(' ', null, PGP));
  }

  @IsTest
  static void rowDoesNotBelongWhenOppCodeIsAnotherRecordId() {
    Assert.isFalse(
      belongs(OTHER_ORG_OPP_ID, PGP, PGP),
      'record Id of another org / opportunity, even with a matching PGP number'
    );
    Assert.isFalse(belongs(OTHER_ORG_OPP_ID, null, PGP), 'other record Id only');
  }

  @IsTest
  static void rowDoesNotBelongWhenOppCodeIsNotARecordId() {
    Assert.isFalse(
      belongs(PGP, null, PGP),
      'OPP_CODE carries the record Id, not the PGP number'
    );
  }

  @IsTest
  static void rowDoesNotBelongWhenOppNameIsAnotherPgpNumber() {
    Assert.isFalse(
      belongs(String.valueOf(OPP_ID), 'PGP-0000999-2026', PGP),
      'matching record Id but another PGP number'
    );
    Assert.isFalse(belongs(null, 'PGP-0000999-2026', PGP), 'other PGP number only');
  }

  @IsTest
  static void rowDoesNotBelongWhenTheOpportunityHasNoPgpNumber() {
    Assert.isFalse(belongs(null, PGP, null));
  }

  @IsTest
  static void belongsToOpportunityIsNullSafe() {
    Assert.isFalse(
      NpdRfqStatusService.belongsToOpportunity(
        null,
        NpdRfqStatusTestData.inMemoryOpp(PGP, 'x', null, null)
      ),
      'null row'
    );
    Assert.isFalse(
      NpdRfqStatusService.belongsToOpportunity(rfq('1'), null),
      'null opportunity'
    );
  }
}