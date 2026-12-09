// Bulk tests for NpdRfqStatusBatch: 251 Opportunities (crosses the 200-record trigger chunk) processed as two executes,
// 200 + 51, with one SAP callout (one IT_FILTER item per Opportunity) per execute.
// Why two test methods: an execute does its callout first and its DML afterwards, so a second execute in the same test
// transaction would make a callout after DML ("uncommitted work pending"). Each method therefore runs one execute
// against its own slice of the same 251 records; together they cover the 200 + 51 split.
// The 251 Opportunities are created with ONE insert in @TestSetup (no further DML there) so that the Opportunity
// automation of the insert (flow 'Opportunity After Save' costs many SOQL queries per DML) does not share governor
// limits with the measured execute (Test.startTest()/stopTest()).
// The SAP status maps to the stage the Opportunities are already in (Feasibility Study): the batch itself is bulk-tested
// (callout, row matching, 200 / 51 updates) without also running the stage-change automation for every record.
@IsTest
private class NpdRfqStatusBatchBulkTest {
  private static final String TAG_ADMIN = 'bulkAdmin';
  private static final Integer FIRST_CHUNK = 200;

  @TestSetup
  static void setup() {
    NpdRfqStatusTestData.createUser(
      NpdRfqStatusTestData.PROFILE_ADMIN,
      TAG_ADMIN
    );
    System.runAs(NpdRfqStatusTestData.getUser(TAG_ADMIN)) {
      Account acct = NpdRfqStatusTestData.createBranchAccount(
        'Npd Bulk Account'
      );
      // One bulk insert; the before-save flow starts NPD Opportunities in Feasibility Study, so no stage DML follows
      NpdRfqStatusTestData.createNpdOpps(
        acct,
        'Bulk NPD',
        251,
        NpdRfqStatusTestData.STAGE_FEASIBILITY_STUDY
      );
    }
  }

  // All 251 Opportunities in a stable order (the order a QueryLocator would hand them to execute())
  private static List<Opportunity> allOpps() {
    List<Opportunity> all = [
      SELECT
        Id,
        Name,
        Opportunity_Id__c,
        SAP_RFQ_Number__c,
        Sales_Org__c,
        Division__c,
        StageName,
        SAP_RFQ_Status__c
      FROM Opportunity
      WHERE Name LIKE 'Bulk NPD %'
      ORDER BY Id
    ];
    Assert.areEqual(251, all.size(), 'Test data');
    return all;
  }

  private static List<Opportunity> slice(
    List<Opportunity> all,
    Integer fromIndex,
    Integer toIndexExclusive
  ) {
    List<Opportunity> part = new List<Opportunity>();
    for (Integer i = fromIndex; i < toIndexExclusive; i++) {
      part.add(all[i]);
    }
    return part;
  }

  // One execute() as the admin test user for the given scope; asserts the one-callout-per-execute contract
  private static void runAndAssertChunk(List<Opportunity> scope) {
    NpdRfqStatusBatch.rulesOverride = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleFeasibilityStudy()
    };
    NpdRfqStatusBatch.stagesOverride = NpdRfqStatusTestData.stages();
    Set<Id> ids = new Set<Id>();
    List<Map<String, Object>> rows = new List<Map<String, Object>>();
    for (Opportunity o : scope) {
      ids.add(o.Id);
      rows.add(
        NpdRfqStatusTestData.row(
          '000' + o.SAP_RFQ_Number__c,
          'Feasibility in Progress',
          String.valueOf(o.Id)
        )
      );
    }
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      NpdRfqStatusTestData.okBody(rows)
    );
    Test.setMock(HttpCalloutMock.class, mock);
    NpdRfqStatusBatch batch = new NpdRfqStatusBatch();

    System.runAs(NpdRfqStatusTestData.getUser(TAG_ADMIN)) {
      Test.startTest();
      batch.execute(null, scope);
      Test.stopTest();
    }

    Assert.areEqual(1, mock.apiCalls, 'One callout for the whole scope');
    Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(
      mock.lastBody
    );
    Assert.areEqual(
      scope.size(),
      ((List<Object>) ((Map<String, Object>) sent.get('IT_FILTER')).get('item'))
        .size(),
      'One IT_FILTER item per Opportunity'
    );
    Assert.areEqual(scope.size(), batch.processed);
    Assert.areEqual(scope.size(), batch.updated, 'Every record saved');
    Assert.areEqual(0, batch.updateFailures);
    Assert.areEqual(0, batch.noSapRow);
    Assert.areEqual(
      0,
      batch.stageChanged,
      'Stage already matches the stage the rule reaches'
    );
    Assert.areEqual(
      scope.size(),
      [
        SELECT COUNT()
        FROM Opportunity
        WHERE
          Id IN :ids
          AND SAP_RFQ_Status__c = 'Feasibility in Progress'
          AND SAP_Status_Last_Synced__c != NULL
      ],
      'Status and sync time stored on every record of the chunk'
    );
  }

  @IsTest
  static void firstChunkOf200OpportunitiesIsProcessedInOneCallout() {
    List<Opportunity> all = allOpps();

    runAndAssertChunk(slice(all, 0, FIRST_CHUNK));
  }

  @IsTest
  static void secondChunkOf51OpportunitiesIsProcessedInOneCallout() {
    List<Opportunity> all = allOpps();

    runAndAssertChunk(slice(all, FIRST_CHUNK, all.size()));
  }
}