@isTest
public class SapIncoLocationControllerTest {
  private static final String ROW_JSON =
    '{"LOCNO": "0006000023", "LOCT": "1021", "LOCDESC": "PGL 1130",' +
    ' "PARTNER": "6000023", "PARTNER_NAME": "PGL 1130"}';

  // One row in the shape CPI actually returns (inside { "root": { "Sales_Details": [...] } })
  private static final String SAP_ROW_JSON =
    '{"LOCATION_ID": "PORT_HAZIRA", "LOCATION_DESCR": "PORT HAZIRA", "LOC_TYPE": "1100",' +
    ' "PARTNER": "BP5110", "PARTNER_NAME": "PGP GLASS EUROPE SRL"}';

  // Captures the last CPI request so tests can verify the payload sent to SAP
  private static HttpRequest lastRequest;

  // Tests call the (mocked) CPI endpoint regardless of the SAP_Inco_Location_Sample_Data label value in the org
  static {
    SapIncoLocationController.sampleDataOverride = false;
  }

  // Returns a token for the SAP_Token callout and the configured status/body for the location callout.
  // Set timeout to simulate a callout timeout on the location callout.
  public class MockSap implements HttpCalloutMock {
    Integer statusCode;
    String body;
    Integer tokenStatus = 200;
    Boolean timeout = false;

    MockSap(Integer statusCode, String body) {
      this.statusCode = statusCode;
      this.body = body;
    }

    public HTTPResponse respond(HTTPRequest req) {
      HTTPResponse response = new HTTPResponse();
      if (req.getEndpoint().contains('Token')) {
        response.setStatusCode(tokenStatus);
        response.setBody(
          tokenStatus == 200
            ? '{"access_token": "test_access_token"}'
            : '{"error": "unauthorized"}'
        );
        return response;
      }
      lastRequest = req;
      if (timeout) {
        throw new CalloutException('Read timed out');
      }
      response.setStatusCode(statusCode);
      response.setBody(body);
      return response;
    }
  }

  @TestSetup
  static void setupTestData() {
    Account acc = new Account(
      Name = 'Inco Location Test',
      Country__c = 'IN',
      AccountNumber = '600990001'
    );
    insert acc;
    // Incoterm_Location__c is required on Sales Area
    insert new List<Sales_Area__c>{
      new Sales_Area__c(
        Account__c = acc.Id,
        Sales_Org__c = '1100',
        Distribution_Channel__c = '01',
        Division__c = '00',
        Inco_Terms__c = 'CIF',
        Incoterm_Location__c = 'Pune'
      ),
      new Sales_Area__c(
        Account__c = acc.Id,
        Sales_Org__c = '1100',
        Distribution_Channel__c = '02',
        Division__c = '00',
        Incoterm_Location__c = 'Mumbai'
      )
    };
  }

  private static Id salesAreaId(Boolean withIncoTerms) {
    return withIncoTerms
      ? [SELECT Id FROM Sales_Area__c WHERE Inco_Terms__c != NULL LIMIT 1].Id
      : [SELECT Id FROM Sales_Area__c WHERE Inco_Terms__c = NULL LIMIT 1].Id;
  }

  // Runs getLocations and returns the AuraHandledException message, or null when no exception was thrown
  private static String errorFrom(Id recordId) {
    try {
      SapIncoLocationController.getLocations(recordId);
    } catch (AuraHandledException e) {
      return e.getMessage();
    }
    return null;
  }

  @isTest
  static void testWrappedResponse() {
    Test.setMock(
      HttpCalloutMock.class,
      new MockSap(200, '{"locations": [' + ROW_JSON + ']}')
    );

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(true)
    );
    Test.stopTest();

    System.assertEquals(1, rows.size(), 'One location row expected');
    System.assertEquals(
      '0006000023',
      rows[0].LOCNO,
      'LOCNO should keep its leading zeros'
    );
    System.assertEquals(
      'PGL 1130',
      rows[0].PARTNER_NAME,
      'PARTNER_NAME should be mapped'
    );

    System.assertEquals(
      'POST',
      lastRequest.getMethod(),
      'Callout should be a POST'
    );
    System.assert(
      lastRequest.getEndpoint().startsWith('callout:SAP_Endpoint/'),
      'Callout should use SAP_Endpoint'
    );
    System.assertEquals(
      'Bearer test_access_token',
      lastRequest.getHeader('Authorization'),
      'Bearer token expected'
    );
    System.assertEquals(
      'application/json',
      lastRequest.getHeader('Content-Type'),
      'JSON content type expected'
    );
    System.assertEquals(
      '{}',
      lastRequest.getBody(),
      'Request body should be an empty JSON object, with no Sales Area data'
    );
  }

  @isTest
  static void testCpiRootSalesDetailsResponse() {
    Test.setMock(
      HttpCalloutMock.class,
      new MockSap(
        200,
        '{"root": {"Sales_Details": [' +
          SAP_ROW_JSON +
          ',' +
          SAP_ROW_JSON.replace('PORT_HAZIRA', '0006000023') +
          ']}}'
      )
    );

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(true)
    );
    Test.stopTest();

    System.assertEquals(2, rows.size(), 'Two Sales_Details rows expected');
    SapIncoLocationController.LocationRow row = rows[0];
    System.assertEquals('PORT_HAZIRA', row.LOCNO, 'LOCATION_ID -> LOCNO');
    System.assertEquals('1100', row.LOCT, 'LOC_TYPE -> LOCT');
    System.assertEquals('PORT HAZIRA', row.LOCDESC, 'LOCATION_DESCR -> LOCDESC');
    System.assertEquals('BP5110', row.PARTNER, 'PARTNER mapped');
    System.assertEquals(
      'PGP GLASS EUROPE SRL',
      row.PARTNER_NAME,
      'PARTNER_NAME mapped'
    );
    System.assertEquals(
      '0006000023',
      rows[1].LOCNO,
      'LOCATION_ID keeps its leading zeros'
    );
  }

  @isTest
  static void testCpiSingleRowObject() {
    // CPI sends a single object, not an array, when SAP returns one row
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.parseLocations(
      '{"root": {"Sales_Details": ' + SAP_ROW_JSON + '}}'
    );
    System.assertEquals(1, rows.size(), 'Single object gives one row');
    System.assertEquals('PORT_HAZIRA', rows[0].LOCNO, 'Single row mapped');
  }

  @isTest
  static void testCpiEmptyAndMissingSalesDetails() {
    System.assertEquals(
      0,
      SapIncoLocationController.parseLocations('{"root": {"Sales_Details": []}}')
        .size(),
      'Empty Sales_Details gives an empty list'
    );
    System.assertEquals(
      0,
      SapIncoLocationController.parseLocations('{"root": {}}').size(),
      'Missing Sales_Details gives an empty list'
    );
    System.assertEquals(
      0,
      SapIncoLocationController.parseLocations('{"root": ""}').size(),
      'Empty root gives an empty list'
    );
  }

  @isTest
  static void testNonStringValuesAndNonObjectRows() {
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.parseLocations(
      '{"root": {"Sales_Details": [{"LOCATION_ID": 1130, "LOC_TYPE": null}, "junk"]}}'
    );
    System.assertEquals(1, rows.size(), 'Non-object entries are skipped');
    System.assertEquals('1130', rows[0].LOCNO, 'Numbers become strings');
    System.assertEquals(null, rows[0].LOCT, 'Null stays null');
  }

  @isTest
  static void testBareArrayResponse() {
    Test.setMock(
      HttpCalloutMock.class,
      new MockSap(
        200,
        '[' +
          ROW_JSON +
          ',' +
          ROW_JSON.replace('0006000023', '0006000024') +
          ']'
      )
    );

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(true)
    );
    Test.stopTest();

    System.assertEquals(2, rows.size(), 'Two location rows expected');
    System.assertEquals('0006000024', rows[1].LOCNO, 'Second LOCNO expected');
  }

  @isTest
  static void testEmptyList() {
    Test.setMock(HttpCalloutMock.class, new MockSap(200, '{"locations": []}'));

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(true)
    );
    Test.stopTest();

    System.assertEquals(0, rows.size(), 'Empty list expected');
  }

  @isTest
  static void testEmptyBodyAndMissingWrapperKey() {
    System.assertEquals(
      0,
      SapIncoLocationController.parseLocations('').size(),
      'Blank body gives an empty list'
    );
    System.assertEquals(
      0,
      SapIncoLocationController.parseLocations('[]').size(),
      'Empty array gives an empty list'
    );
    System.assertEquals(
      0,
      SapIncoLocationController.parseLocations('{}').size(),
      'Missing locations key gives an empty list'
    );
  }

  @isTest
  static void testNon200() {
    Test.setMock(
      HttpCalloutMock.class,
      new MockSap(500, 'Internal Server Error')
    );

    Test.startTest();
    String message = errorFrom(salesAreaId(true));
    Test.stopTest();

    System.assert(
      message != null && message.contains('HTTP 500'),
      'Friendly SAP error expected: ' + message
    );
  }

  @isTest
  static void testTimeout() {
    MockSap mock = new MockSap(200, '[]');
    mock.timeout = true;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    String message = errorFrom(salesAreaId(true));
    Test.stopTest();

    System.assert(
      message != null && message.contains('did not respond in time'),
      'Timeout message expected: ' + message
    );
  }

  @isTest
  static void testInvalidJson() {
    Test.setMock(
      HttpCalloutMock.class,
      new MockSap(200, '<html>not json</html>')
    );

    Test.startTest();
    String message = errorFrom(salesAreaId(true));
    Test.stopTest();

    System.assert(
      message != null && message.contains('could not be read'),
      'Unreadable response message expected: ' + message
    );
  }

  @isTest
  static void testFailedToken() {
    MockSap mock = new MockSap(200, '[]');
    mock.tokenStatus = 401;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    String message = errorFrom(salesAreaId(true));
    Test.stopTest();

    System.assert(
      message != null && message.contains('Could not connect to SAP'),
      'Token error expected: ' + message
    );
    System.assertEquals(
      null,
      lastRequest,
      'No location callout should be made without a token'
    );
  }

  @isTest
  static void testBlankIncoTermsStillCallsSap() {
    Test.setMock(HttpCalloutMock.class, new MockSap(200, '[' + ROW_JSON + ']'));

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(false)
    );
    Test.stopTest();

    System.assertEquals(
      1,
      rows.size(),
      'Blank Inco Terms should no longer block the SAP call'
    );
    System.assertNotEquals(null, lastRequest, 'SAP should be called');
    System.assertEquals('{}', lastRequest.getBody(), 'Empty JSON body expected');
  }

  @isTest
  static void testSampleDataSkipsCallout() {
    SapIncoLocationController.sampleDataOverride = true;
    Test.setMock(HttpCalloutMock.class, new MockSap(500, 'CPI down'));

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(true)
    );
    List<SapIncoLocationController.LocationRow> blankIncoTermsRows = SapIncoLocationController.getLocations(
      salesAreaId(false)
    );
    Test.stopTest();

    System.assertEquals(3, rows.size(), 'Three sample rows expected');
    System.assertEquals(
      '0006000023',
      rows[0].LOCNO,
      'Sample LOCNO keeps leading zeros'
    );
    System.assertEquals(
      3,
      blankIncoTermsRows.size(),
      'Sample rows also returned when Inco Terms is blank'
    );
    System.assertEquals(null, lastRequest, 'No CPI callout in sample mode');
  }

  @isTest
  static void testLabelSwitchReadWhenNoOverride() {
    SapIncoLocationController.sampleDataOverride = null;
    Test.setMock(HttpCalloutMock.class, new MockSap(200, '[' + ROW_JSON + ']'));

    Test.startTest();
    List<SapIncoLocationController.LocationRow> rows = SapIncoLocationController.getLocations(
      salesAreaId(true)
    );
    Test.stopTest();

    // Label FALSE -> 1 mocked CPI row, label TRUE -> 3 sample rows
    Boolean labelOn = 'TRUE'
      .equalsIgnoreCase(System.Label.SAP_Inco_Location_Sample_Data);
    System.assertEquals(
      labelOn ? 3 : 1,
      rows.size(),
      'Row count should follow the label'
    );
  }

  @isTest
  static void testNullId() {
    Test.startTest();
    String nullMessage = errorFrom(null);
    Test.stopTest();

    System.assert(
      nullMessage != null && nullMessage.contains('required'),
      'Null ID message expected: ' + nullMessage
    );
    System.assertEquals(null, lastRequest, 'No callout without a Sales Area Id');
  }
}