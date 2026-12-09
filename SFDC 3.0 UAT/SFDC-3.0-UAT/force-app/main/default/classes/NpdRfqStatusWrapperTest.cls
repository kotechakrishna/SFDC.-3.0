// Contract tests for NpdRfqStatusWrapper: request JSON sent to CPI and the ZGBSDFM_SFDC_RFQ_STATUS response shape.
@IsTest
private class NpdRfqStatusWrapperTest {
  @IsTest
  static void requestSendsOnlyFilledFilterFields() {
    NpdRfqStatusWrapper.FilterItem filter = new NpdRfqStatusWrapper.FilterItem();
    filter.RFQ_ID = '2025030008';
    filter.SALES_ORG = '1100';
    filter.DIVISION = '00';

    NpdRfqStatusWrapper.FilterTable table = new NpdRfqStatusWrapper.FilterTable();
    table.item = new List<NpdRfqStatusWrapper.FilterItem>{ filter };

    NpdRfqStatusWrapper.RfqStatusRequest request = new NpdRfqStatusWrapper.RfqStatusRequest();
    request.IT_FILTER = table;

    Test.startTest();
    String body = JSON.serialize(request, true);
    Test.stopTest();

    Map<String, Object> root = (Map<String, Object>) JSON.deserializeUntyped(
      body
    );
    Assert.areEqual(
      1,
      root.size(),
      'Unset I_ERDAT_FROM / I_ERDAT_TO are not sent: ' + body
    );
    List<Object> items = (List<Object>) ((Map<String, Object>) root.get(
        'IT_FILTER'
      ))
      .get('item');
    Map<String, Object> row = (Map<String, Object>) items[0];
    Assert.areEqual(1, items.size(), 'One filter item per RFQ');
    Assert.areEqual(
      3,
      row.size(),
      'Only RFQ_ID, SALES_ORG and DIVISION are sent: ' + body
    );
    Assert.areEqual('2025030008', row.get('RFQ_ID'));
    Assert.areEqual('1100', row.get('SALES_ORG'));
    Assert.areEqual('00', row.get('DIVISION'));
  }

  @IsTest
  static void responseDeserializesRfqFeasibilitiesAndReturn() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"OPP_NAME":"Amber 100 ml bottle","OPP_CODE":"PGP-0000001-2026",' +
      '"RFQ_ID":"2025030008","RFQ_STATUS":"Feasibility in Progress","DRAW_REQ":"X","DRAW_DMS":"",' +
      '"DECO_REQ":"X","SAMPLE_REQ_YN":"Y","MESSAGE":"",' +
      '"FEASIBILITY":{"item":[{"FEASB":"1","FEASB_STATUS":"In Progress",' +
      '"FEAS_DATE":"2026-11-10","COST_STATUS":"Completed","COST_DATE":"2026-11-11",' +
      '"DECO_COST_STATUS":"Pending"}]}}]},' +
      '"ET_RETURN":{"item":[{"TYPE":"S","ID":"ZGBSD","NUMBER":"001",' +
      '"MESSAGE":"1 opportunity record(s) returned","ROW":0,"SYSTEM":"S4DCLNT240"}]}}';

    Test.startTest();
    NpdRfqStatusWrapper.RfqStatusResponse response = (NpdRfqStatusWrapper.RfqStatusResponse) JSON.deserialize(
      body,
      NpdRfqStatusWrapper.RfqStatusResponse.class
    );
    Test.stopTest();

    NpdRfqStatusWrapper.RfqStatus rfq = response.ET_RFQ_STATUS.item[0];
    Assert.areEqual('2025030008', rfq.RFQ_ID);
    Assert.areEqual('PGP-0000001-2026', rfq.OPP_CODE);
    Assert.areEqual(
      'Feasibility in Progress',
      rfq.RFQ_STATUS,
      'Status fields carry the text'
    );
    Assert.areEqual('Y', rfq.SAMPLE_REQ_YN);

    NpdRfqStatusWrapper.Feasibility feasibility = rfq.FEASIBILITY.item[0];
    Assert.areEqual('1', feasibility.FEASB);
    Assert.areEqual('In Progress', feasibility.FEASB_STATUS);
    Assert.areEqual('Completed', feasibility.COST_STATUS);
    Assert.areEqual('Pending', feasibility.DECO_COST_STATUS);
    Assert.areEqual('2026-11-11', feasibility.COST_DATE);
    Assert.isNull(
      feasibility.PACK_STATUS,
      'Fields SAP does not send stay null'
    );

    NpdRfqStatusWrapper.ReturnMessage ret = response.ET_RETURN.item[0];
    Assert.areEqual('S', ret.TYPE);
    Assert.areEqual('1 opportunity record(s) returned', ret.MESSAGE);
    Assert.areEqual(
      'ZGBSD',
      ret.ID,
      'Reserved-word keys NUMBER / SYSTEM are ignored without error'
    );
    Assert.areEqual(0, ret.ROW);
  }

  @IsTest
  static void noRfqRowMessageAndEmptyResult() {
    String body =
      '{"ET_RFQ_STATUS":{"item":[{"OPP_CODE":"PGP-0000002-2026","RFQ_ID":"",' +
      '"MESSAGE":"No RFQ created yet for this opportunity"}]},' +
      '"ET_RETURN":{"item":[{"TYPE":"I","MESSAGE":"No opportunity found for the given search values"}]}}';

    Test.startTest();
    NpdRfqStatusWrapper.RfqStatusResponse response = (NpdRfqStatusWrapper.RfqStatusResponse) JSON.deserialize(
      body,
      NpdRfqStatusWrapper.RfqStatusResponse.class
    );
    NpdRfqStatusWrapper.Result result = new NpdRfqStatusWrapper.Result();
    result.statusCode = 200;
    result.returnType = response.ET_RETURN.item[0].TYPE;
    result.returnMessage = response.ET_RETURN.item[0].MESSAGE;
    result.rfqs = response.ET_RFQ_STATUS.item;
    Test.stopTest();

    Assert.areEqual('I', result.returnType);
    Assert.areEqual(
      'No RFQ created yet for this opportunity',
      result.rfqs[0].MESSAGE
    );
    Assert.isNull(
      result.rfqs[0].FEASIBILITY,
      'No feasibility table when SAP sends none'
    );
  }

  // ---------------------------------------------------------------- whitelisted accessors used by NpdStageResolver

  private static NpdRfqStatusWrapper.RfqStatus fullRfq() {
    NpdRfqStatusWrapper.RfqStatus r = new NpdRfqStatusWrapper.RfqStatus();
    r.RFQ_ID = '2025030001';
    r.RFQ_STATUS = 'Business Awarded';
    r.DRAW_REQ = 'Y';
    r.DECO_REQ = 'X';
    r.SAMPLE_REQ_YN = 'N';
    r.DRAW_DMS = 'DMS-1';
    r.OPP_CODE = 'PGP-0000001-2026';
    r.OPP_NAME = 'Amber bottle';
    r.MESSAGE = 'not whitelisted';
    return r;
  }

  private static NpdRfqStatusWrapper.Feasibility fullFeasibility() {
    NpdRfqStatusWrapper.Feasibility f = new NpdRfqStatusWrapper.Feasibility();
    f.FEASB = '1';
    f.FEASB_STATUS = 'Completed';
    f.DECO_STATUS = 'Approved';
    f.DRW_STATUS = 'Released';
    f.PACK_STATUS = 'Open';
    f.PACK_FEAS_STAT = 'Done';
    f.COST_STATUS = 'Costed';
    f.DECO_COST_STATUS = 'Deco costed';
    f.FEAS_DATE = '2026-11-10';
    return f;
  }

  @IsTest
  static void rfqStatusGetValueReturnsEveryWhitelistedField() {
    NpdRfqStatusWrapper.RfqStatus r = fullRfq();

    Assert.areEqual('2025030001', r.getValue('RFQ_ID'));
    Assert.areEqual('Business Awarded', r.getValue('RFQ_STATUS'));
    Assert.areEqual('Y', r.getValue('DRAW_REQ'));
    Assert.areEqual('X', r.getValue('DECO_REQ'));
    Assert.areEqual('N', r.getValue('SAMPLE_REQ_YN'));
    Assert.areEqual('DMS-1', r.getValue('DRAW_DMS'));
    Assert.areEqual('PGP-0000001-2026', r.getValue('OPP_CODE'));
    Assert.areEqual('Amber bottle', r.getValue('OPP_NAME'));
  }

  @IsTest
  static void rfqStatusGetValueIgnoresCaseAndPadding() {
    Assert.areEqual('Business Awarded', fullRfq().getValue('  rfq_status '));
  }

  @IsTest
  static void rfqStatusGetValueIsNullForUnknownOrNonWhitelistedNamesAndNull() {
    NpdRfqStatusWrapper.RfqStatus r = fullRfq();

    Assert.isNull(r.getValue('NOT_A_FIELD'));
    Assert.isNull(r.getValue('MESSAGE'), 'MESSAGE is not whitelisted');
    Assert.isNull(r.getValue('FEASIBILITY'));
    Assert.isNull(r.getValue(null));
  }

  @IsTest
  static void feasibilityGetValueReturnsEveryWhitelistedField() {
    NpdRfqStatusWrapper.Feasibility f = fullFeasibility();

    Assert.areEqual('1', f.getValue('FEASB'));
    Assert.areEqual('Completed', f.getValue('FEASB_STATUS'));
    Assert.areEqual('Approved', f.getValue('DECO_STATUS'));
    Assert.areEqual('Released', f.getValue('DRW_STATUS'));
    Assert.areEqual('Open', f.getValue('PACK_STATUS'));
    Assert.areEqual('Done', f.getValue('PACK_FEAS_STAT'));
    Assert.areEqual('Costed', f.getValue('COST_STATUS'));
    Assert.areEqual('Deco costed', f.getValue('DECO_COST_STATUS'));
  }

  @IsTest
  static void feasibilityGetValueIgnoresCaseAndPadding() {
    Assert.areEqual('Completed', fullFeasibility().getValue(' feasb_status '));
  }

  @IsTest
  static void feasibilityGetValueIsNullForUnknownOrNonWhitelistedNamesAndNull() {
    NpdRfqStatusWrapper.Feasibility f = fullFeasibility();

    Assert.isNull(f.getValue('NOT_A_FIELD'));
    Assert.isNull(f.getValue('FEAS_DATE'), 'Dates are not whitelisted');
    Assert.isNull(
      f.getValue('FEAS_STATUS'),
      'The WSDL name is renamed by the service, not read here'
    );
    Assert.isNull(f.getValue(null));
  }
}