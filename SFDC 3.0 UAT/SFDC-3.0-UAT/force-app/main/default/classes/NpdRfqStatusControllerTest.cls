// Tests for NpdRfqStatusController (on-open SAP RFQ status display): filtering to the Opportunity's own row, local
// "info" results that need no callout, SAP failure reporting, access errors, and the no-DML guarantee.
@IsTest
private class NpdRfqStatusControllerTest {
  private static final String TAG_ADMIN = 'ctlAdmin';
  private static final String TAG_NO_ACCESS = 'ctlNoAccess';

  @TestSetup
  static void setup() {
    NpdRfqStatusTestData.createUser(
      NpdRfqStatusTestData.PROFILE_ADMIN,
      TAG_ADMIN
    );
    NpdRfqStatusTestData.createUser(
      NpdRfqStatusTestData.PROFILE_NO_ACCESS,
      TAG_NO_ACCESS
    );
    System.runAs(NpdRfqStatusTestData.getUser(TAG_ADMIN)) {
      Account acct = NpdRfqStatusTestData.createBranchAccount(
        'Npd Ctl Account'
      );
      // ONE insert (the Opportunity automation costs many SOQL queries per DML); 'Ctl NPD 2' has no RFQ number yet
      insert new List<Opportunity>{
        NpdRfqStatusTestData.buildNpdOpp(
          acct,
          'Ctl NPD 1',
          NpdRfqStatusTestData.rfqNumber(1)
        ),
        NpdRfqStatusTestData.buildNpdOpp(acct, 'Ctl NPD 2', null),
        NpdRfqStatusTestData.buildNonNpdOpp(
          acct,
          'Ctl EPA',
          NpdRfqStatusTestData.rfqNumber(5)
        )
      };
    }
  }

  // ---------------------------------------------------------------- helpers

  private static Opportunity oppByName(String name) {
    return [
      SELECT
        Id,
        Opportunity_Id__c,
        SAP_RFQ_Number__c,
        SAP_RFQ_Status__c,
        StageName,
        SystemModstamp,
        Sales_Org__c,
        Division__c
      FROM Opportunity
      WHERE Name = :name
      LIMIT 1
    ];
  }

  // SAP pads RFQ numbers with leading zeros
  private static String sapRfq(Opportunity opp) {
    return '000' + opp.SAP_RFQ_Number__c;
  }

  // Runs the controller as the System Administrator test user with the given mock
  private static NpdRfqStatusWrapper.Result call(
    Id oppId,
    NpdRfqStatusTestData.RfqMock mock
  ) {
    Test.setMock(HttpCalloutMock.class, mock);
    NpdRfqStatusWrapper.Result result;
    System.runAs(NpdRfqStatusTestData.getUser(TAG_ADMIN)) {
      Test.startTest();
      result = NpdRfqStatusController.getRfqStatus(oppId);
      Test.stopTest();
    }
    return result;
  }

  private static NpdRfqStatusTestData.RfqMock okMock(
    List<Map<String, Object>> rows
  ) {
    return new NpdRfqStatusTestData.RfqMock(
      200,
      NpdRfqStatusTestData.okBody(rows)
    );
  }

  // ---------------------------------------------------------------- happy path

  @IsTest
  static void happyPathReturnsOnlyTheRowOfThisOpportunity() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row('0002025030999', 'Other RFQ', null),
        NpdRfqStatusTestData.row(
          sapRfq(opp),
          'In Process',
          String.valueOf(opp.Id)
        )
      }
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('S', result.returnType);
    Assert.areEqual(1, result.rfqs.size(), 'Only the matching row is returned');
    Assert.areEqual(sapRfq(opp), result.rfqs[0].RFQ_ID);
    Assert.areEqual('In Process', result.rfqs[0].RFQ_STATUS);
  }

  @IsTest
  static void happyPathSendsOnlyThisOpportunitysSearchKeysAndHidesRawBodies() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row(
          sapRfq(opp),
          'In Process',
          String.valueOf(opp.Id)
        )
      }
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(1, mock.apiCalls, 'One SAP call');
    Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(
      mock.lastBody
    );
    List<Object> items = (List<Object>) ((Map<String, Object>) sent.get(
        'IT_FILTER'
      ))
      .get('item');
    Assert.areEqual(1, items.size());
    Map<String, Object> filterRow = (Map<String, Object>) items[0];
    Assert.areEqual(opp.SAP_RFQ_Number__c, filterRow.get('RFQ_ID'));
    Assert.areEqual(opp.Sales_Org__c, filterRow.get('SALES_ORG'));
    Assert.areEqual(opp.Division__c, filterRow.get('DIVISION'));
    Assert.isNull(
      result.responseBody,
      'Raw SAP body is not returned to the browser'
    );
    Assert.isNull(
      result.payload,
      'Request payload is not returned to the browser'
    );
  }

  @IsTest
  static void rowWithBlankCodeAndNameIsShown() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row(sapRfq(opp), 'In Process', null)
      }
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(
      1,
      result.rfqs.size(),
      'A row without OPP_CODE / OPP_NAME is accepted'
    );
  }

  @IsTest
  static void rowIdentifiedByRecordIdAndPgpNumberInAnyCaseIsShown() {
    Opportunity opp = oppByName('Ctl NPD 1');
    // SAP keys as NdpTransformer sends them: OPP_CODE = record Id, OPP_NAME = PGP number
    Map<String, Object> sapRow = NpdRfqStatusTestData.row(
      sapRfq(opp),
      'In Process',
      String.valueOf(opp.Id)
    );
    sapRow.put('OPP_NAME', ' ' + opp.Opportunity_Id__c.toLowerCase() + ' ');

    NpdRfqStatusWrapper.Result result = call(
      opp.Id,
      okMock(new List<Map<String, Object>>{ sapRow })
    );

    Assert.areEqual(
      1,
      result.rfqs.size(),
      'OPP_CODE = record Id and OPP_NAME = PGP number are accepted'
    );
  }

  @IsTest
  static void cpiReplyWithRfqRowMergedIntoEtReturnIsShown() {
    Opportunity opp = oppByName('Ctl NPD 1');
    // CPI reply shape of 2026-11-17: "root" wrapper, RFQ row inside the ET_RETURN row, FEASIBIITY spelling
    String body = JSON.serialize(
      new Map<String, Object>{
        'root' => new Map<String, Object>{
          'ET_RETURN' => new Map<String, Object>{
            'item' => new List<Object>{
              new Map<String, Object>{
                'TYPE' => 'S',
                'NUMBER' => '000',
                'ROW' => '0',
                'SYSTEM' => '',
                'OPP_CODE' => String.valueOf(opp.Id),
                'OPP_NAME' => opp.Opportunity_Id__c,
                'RFQ_ID' => sapRfq(opp),
                'RFQ_STATUS' => 'Initial',
                'DECO_REQ' => 'Y',
                'SAMPLE_REQ_YN' => 'N',
                'MESSAGE' => 'No feasibility created yet for this RFQ',
                'FEASIBIITY' => ''
              }
            }
          }
        }
      }
    );

    NpdRfqStatusWrapper.Result result = call(
      opp.Id,
      new NpdRfqStatusTestData.RfqMock(200, body)
    );

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('S', result.returnType);
    Assert.areEqual(1, result.rfqs.size());
    Assert.areEqual('Initial', result.rfqs[0].RFQ_STATUS);
    Assert.areEqual(
      'No feasibility created yet for this RFQ',
      result.rfqs[0].MESSAGE
    );
  }

  @IsTest
  static void rowOfAnotherOpportunityIsHidden() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        // Record Id of an Opportunity in another org
        NpdRfqStatusTestData.row(sapRfq(opp), 'In Process', '006F700000IGvDtIAL')
      }
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.isTrue(
      result.rfqs.isEmpty(),
      'The other opportunity\'s data is not shown'
    );
    Assert.areEqual('I', result.returnType);
    Assert.areEqual(NpdRfqStatusController.MSG_OTHER_OPP, result.message);
    Assert.areEqual(NpdRfqStatusController.MSG_OTHER_OPP, result.returnMessage);
    Assert.areEqual(
      'The SAP RFQ number on this Opportunity belongs to another opportunity in SAP.',
      result.message
    );
  }

  @IsTest
  static void rowNotFoundReturnsEmptyRfqs() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row('0002025030999', 'Other RFQ', null)
      }
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(200, result.statusCode);
    Assert.isTrue(result.rfqs.isEmpty(), 'No row for this RFQ number');
  }

  @IsTest
  static void sapReturnTypeEIsPassedThrough() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      NpdRfqStatusTestData.returnBody(
        'E',
        'No search value given',
        new List<Map<String, Object>>()
      )
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('E', result.returnType);
    Assert.areEqual('No search value given', result.returnMessage);
    Assert.isTrue(result.rfqs.isEmpty());
  }

  // ---------------------------------------------------------------- no callout

  @IsTest
  static void blankRfqNumberReturnsInfoWithoutCallout() {
    Opportunity opp = oppByName('Ctl NPD 2');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('I', result.returnType);
    Assert.areEqual(NpdRfqStatusController.MSG_NO_RFQ, result.message);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.areEqual(
      0,
      mock.tokenCalls + mock.apiCalls,
      'No callout without an RFQ number'
    );
  }

  @IsTest
  static void nonNpdRecordTypeReturnsInfoWithoutCallout() {
    Opportunity opp = oppByName('Ctl EPA');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(200, result.statusCode);
    Assert.areEqual('I', result.returnType);
    Assert.areEqual(NpdRfqStatusController.MSG_NOT_NPD, result.message);
    Assert.isTrue(result.rfqs.isEmpty());
    Assert.areEqual(
      0,
      mock.tokenCalls + mock.apiCalls,
      'No callout for a non-NPD Opportunity'
    );
  }

  // ---------------------------------------------------------------- SAP failures (no throw)

  @IsTest
  static void sapServerErrorReturnsGenericMessageWithStatusCode() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      500,
      'stack trace SECRETMARK'
    );

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(500, result.statusCode);
    Assert.areEqual(
      'SAP status is not available right now. Please try again later. (HTTP 500)',
      result.message
    );
    Assert.areEqual(
      NpdRfqStatusController.MSG_SAP_UNAVAILABLE + ' (HTTP 500)',
      result.message
    );
    Assert.isFalse(
      result.message.contains('SECRETMARK'),
      'SAP detail never reaches the browser'
    );
    Assert.isNull(result.responseBody);
    Assert.isNull(result.payload);
    Assert.isTrue(result.rfqs.isEmpty());
  }

  @IsTest
  static void tokenFailureReturnsGenericMessageWith401() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());
    mock.tokenStatus = 401;

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(401, result.statusCode);
    Assert.areEqual(
      NpdRfqStatusController.MSG_SAP_UNAVAILABLE + ' (HTTP 401)',
      result.message
    );
    Assert.areEqual(0, mock.apiCalls);
  }

  @IsTest
  static void calloutExceptionReturnsGenericMessageWith500() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());
    mock.throwOnApi = true;

    NpdRfqStatusWrapper.Result result = call(opp.Id, mock);

    Assert.areEqual(500, result.statusCode);
    Assert.areEqual(
      NpdRfqStatusController.MSG_SAP_UNAVAILABLE + ' (HTTP 500)',
      result.message
    );
    Assert.isFalse(
      result.message.contains('timed out'),
      'Exception text never reaches the browser'
    );
  }

  @IsTest
  static void unparseableSapBodyReturnsGenericMessageWith500() {
    Opportunity opp = oppByName('Ctl NPD 1');

    NpdRfqStatusWrapper.Result result = call(
      opp.Id,
      new NpdRfqStatusTestData.RfqMock(200, '<html>not json</html>')
    );

    Assert.areEqual(500, result.statusCode);
    Assert.areEqual(
      NpdRfqStatusController.MSG_SAP_UNAVAILABLE + ' (HTTP 500)',
      result.message
    );
    Assert.isTrue(result.rfqs.isEmpty());
  }

  // ---------------------------------------------------------------- access / invalid input

  @IsTest
  static void nullOpportunityIdThrowsAuraHandledException() {
    Boolean thrown = false;
    String message;
    try {
      NpdRfqStatusController.getRfqStatus(null);
    } catch (AuraHandledException e) {
      thrown = true;
      message = e.getMessage();
    }

    Assert.isTrue(thrown, 'AuraHandledException expected');
    Assert.areEqual(NpdRfqStatusController.MSG_NO_ACCESS, message);
  }

  @IsTest
  static void unknownOpportunityIdThrowsAuraHandledException() {
    Id unknownId = '006000000000001';
    Boolean thrown = false;
    String message;
    try {
      NpdRfqStatusController.getRfqStatus(unknownId);
    } catch (AuraHandledException e) {
      thrown = true;
      message = e.getMessage();
    }

    Assert.isTrue(thrown, 'AuraHandledException expected');
    Assert.areEqual(NpdRfqStatusController.MSG_NO_ACCESS, message);
  }

  @IsTest
  static void idOfAnotherObjectThrowsAuraHandledException() {
    Account acct = [
      SELECT Id
      FROM Account
      WHERE Name = 'Npd Ctl Account'
      LIMIT 1
    ];
    Boolean thrown = false;
    try {
      NpdRfqStatusController.getRfqStatus(acct.Id);
    } catch (AuraHandledException e) {
      thrown = true;
    }

    Assert.isTrue(thrown, 'An Account Id finds no Opportunity');
  }

  @IsTest
  static void userWithoutOpportunityAccessThrowsAuraHandledException() {
    Opportunity opp = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());
    Test.setMock(HttpCalloutMock.class, mock);
    Boolean thrown = false;
    String message;

    System.runAs(NpdRfqStatusTestData.getUser(TAG_NO_ACCESS)) {
      Test.startTest();
      try {
        NpdRfqStatusController.getRfqStatus(opp.Id);
      } catch (AuraHandledException e) {
        thrown = true;
        message = e.getMessage();
      }
      Test.stopTest();
    }

    Assert.isTrue(thrown, 'AuraHandledException expected');
    Assert.areEqual(NpdRfqStatusController.MSG_NO_ACCESS, message);
    Assert.areEqual(0, mock.apiCalls, 'No SAP call for a user without access');
  }

  // ---------------------------------------------------------------- display only

  @IsTest
  static void controllerNeverUpdatesTheOpportunity() {
    Opportunity before = oppByName('Ctl NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        NpdRfqStatusTestData.row(
          sapRfq(before),
          'Business Awarded',
          String.valueOf(before.Id)
        )
      }
    );

    call(before.Id, mock);

    Opportunity after = oppByName('Ctl NPD 1');
    Assert.areEqual(
      before.StageName,
      after.StageName,
      'Stage is never changed by the display'
    );
    Assert.isNull(
      after.SAP_RFQ_Status__c,
      'Status is never written by the display'
    );
    Assert.areEqual(
      before.SystemModstamp,
      after.SystemModstamp,
      'No DML on the Opportunity'
    );
  }
}