// Tests for NpdRfqStatusBatch (daily SAP -> Salesforce NPD stage sync), for the before-save flow default of new NPD
// Opportunities and for the NPD_Stage_Locked_To_SAP validation rule that protects the stage the batch writes.
// Design:
//  - one execute = one callout. execute() is called directly inside Test.startTest()/stopTest() (a test can only run one
//    scope through the batch engine); one test drives the whole start/execute/finish chain with executeBatch.
//  - rules and stages are injected (NpdRfqStatusBatch.rulesOverride / stagesOverride): NPD_Stage_Rule__mdt rows cannot be
//    inserted and OpportunityStage rows cannot be built in tests. One test runs without overrides (real CMDT / stages).
//  - Governor limits: every Opportunity DML runs the Opportunity automation (flow 'Opportunity After Save' costs many
//    SOQL queries per DML), so @TestSetup creates ALL Opportunities with ONE insert and moves the ones that start in
//    another stage with ONE update; test methods only DML inside Test.startTest()/stopTest().
//  - All data is created as a System Administrator: the stage rule blocks other profiles from changing NPD stages.
@IsTest
private class NpdRfqStatusBatchTest {
  private static final String TAG_ADMIN = 'batchAdmin';
  private static final String TAG_STANDARD = 'batchStd';
  private static final String FS = NpdRfqStatusTestData.STAGE_FEASIBILITY_STUDY;
  private static final String UC = NpdRfqStatusTestData.STAGE_UNDER_COSTING;
  private static final String HOLD = NpdRfqStatusTestData.STAGE_HOLD;
  private static final String DROPPED = NpdRfqStatusTestData.STAGE_RFQ_DROPPED;
  private static final String SAMPLING = NpdRfqStatusTestData.STAGE_SAMPLING;
  private static final String LOCK_MESSAGE = 'are set from SAP';

  @TestSetup
  static void setup() {
    NpdRfqStatusTestData.createUser(
      NpdRfqStatusTestData.PROFILE_ADMIN,
      TAG_ADMIN
    );
    User standard = NpdRfqStatusTestData.createUser(
      NpdRfqStatusTestData.PROFILE_STANDARD,
      TAG_STANDARD
    );
    NpdRfqStatusTestData.grantOpportunityEdit(standard.Id);

    System.runAs(NpdRfqStatusTestData.getUser(TAG_ADMIN)) {
      Account acct = NpdRfqStatusTestData.createBranchAccount(
        'Npd Batch Account'
      );
      List<Opportunity> opps = new List<Opportunity>();
      // Six open NPD Opportunities with RFQ numbers 2025030001..006 (the flow starts them in Feasibility Study)
      for (Integer i = 1; i <= 6; i++) {
        opps.add(
          NpdRfqStatusTestData.buildNpdOpp(
            acct,
            'Batch NPD ' + i,
            NpdRfqStatusTestData.rfqNumber(i)
          )
        );
      }
      // SAP owns Hold and RFQ Dropped: start() still picks those. Commercialized is closed and is not picked.
      // Distinct RFQ numbers (021..024) so they do not collide with the pool.
      opps.add(
        NpdRfqStatusTestData.buildNpdOpp(
          acct,
          'Batch Hold 1',
          NpdRfqStatusTestData.rfqNumber(21)
        )
      );
      opps.add(
        NpdRfqStatusTestData.buildNpdOpp(
          acct,
          'Batch Dropped 1',
          NpdRfqStatusTestData.rfqNumber(22)
        )
      );
      opps.add(
        NpdRfqStatusTestData.buildNpdOpp(
          acct,
          'Batch Commercialized 1',
          NpdRfqStatusTestData.rfqNumber(23)
        )
      );
      opps.add(
        NpdRfqStatusTestData.buildNpdOpp(
          acct,
          'Batch Sampling 1',
          NpdRfqStatusTestData.rfqNumber(24)
        )
      );
      // Excluded by start(): blank RFQ, other record type (owned by the standard user for the rule tests)
      opps.add(NpdRfqStatusTestData.buildNpdOpp(acct, 'Batch NoRfq 1', null));
      Opportunity epa = NpdRfqStatusTestData.buildNonNpdOpp(
        acct,
        'Batch EPA',
        NpdRfqStatusTestData.rfqNumber(9)
      );
      epa.OwnerId = standard.Id;
      opps.add(epa);
      // Opportunities owned by the standard user for the validation-rule tests (no RFQ number: not picked up by start()).
      // The API-only integration licence cannot be granted Opportunity edit in a test, so its exemption is checked manually.
      for (
        String name : new List<String>{
          'Batch Rule 1',
          'Batch Rule 2',
          'Batch RuleSampling 1',
          'Batch RuleHold 1'
        }
      ) {
        Opportunity owned = NpdRfqStatusTestData.buildNpdOpp(acct, name, null);
        owned.OwnerId = standard.Id;
        opps.add(owned);
      }

      insert opps; // ONE insert for every Opportunity
      // ONE update for the stages other than Feasibility Study
      NpdRfqStatusTestData.applyStages(
        opps,
        new Map<String, String>{
          'Batch Hold 1' => HOLD,
          'Batch Dropped 1' => DROPPED,
          'Batch Commercialized 1' => 'Commercialized',
          'Batch Sampling 1' => SAMPLING,
          'Batch RuleSampling 1' => SAMPLING,
          'Batch RuleHold 1' => HOLD
        }
      );
    }
  }

  // ---------------------------------------------------------------- helpers

  private static User admin() {
    return NpdRfqStatusTestData.getUser(TAG_ADMIN);
  }

  // Opportunity as the batch reads it in start()
  private static List<Opportunity> scopeOf(Set<String> names) {
    return [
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
      WHERE Name IN :names
      ORDER BY Name
    ];
  }

  private static Opportunity one(String name) {
    return scopeOf(new Set<String>{ name })[0];
  }

  private static Opportunity reload(Id oppId) {
    return NpdRfqStatusTestData.reload(new Set<Id>{ oppId }).get(oppId);
  }

  // SAP row for the Opportunity: RFQ number padded with leading zeros, OPP_CODE = the record Id, RFQ_STATUS text
  private static Map<String, Object> sapRow(Opportunity opp, String rfqStatus) {
    return NpdRfqStatusTestData.row(
      '000' + opp.SAP_RFQ_Number__c,
      rfqStatus,
      String.valueOf(opp.Id)
    );
  }

  // SAP row with one feasibility per given FEASB_STATUS
  private static Map<String, Object> sapRowWithFeasibilities(
    Opportunity opp,
    String rfqStatus,
    List<String> feasbStatuses
  ) {
    List<Map<String, Object>> items = new List<Map<String, Object>>();
    for (Integer i = 0; i < feasbStatuses.size(); i++) {
      items.add(
        new Map<String, Object>{
          'FEASB' => String.valueOf(i + 1),
          'FEASB_STATUS' => feasbStatuses[i]
        }
      );
    }
    return NpdRfqStatusTestData.withFeasibilities(
      sapRow(opp, rfqStatus),
      items
    );
  }

  private static NpdRfqStatusTestData.RfqMock okMock(
    List<Map<String, Object>> rows
  ) {
    return new NpdRfqStatusTestData.RfqMock(
      200,
      NpdRfqStatusTestData.okBody(rows)
    );
  }

  // Injects the active rules and the stage list (no real CMDT / OpportunityStage lookup)
  private static void useRules(List<NPD_Stage_Rule__mdt> rules) {
    NpdRfqStatusBatch.rulesOverride = rules;
    NpdRfqStatusBatch.stagesOverride = NpdRfqStatusTestData.stages();
  }

  // Feasibility Study (RFQ exists) + Under Costing (all feasibilities Completed)
  private static void useDefaultRules() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleUnderCosting()
      }
    );
  }

  private static NpdRfqStatusBatch runExecute(
    List<Opportunity> scope,
    NpdRfqStatusTestData.RfqMock mock
  ) {
    return runExecuteAs(scope, mock, admin());
  }

  // One execute of the batch (one callout) as the given user
  private static NpdRfqStatusBatch runExecuteAs(
    List<Opportunity> scope,
    NpdRfqStatusTestData.RfqMock mock,
    User runningUser
  ) {
    Test.setMock(HttpCalloutMock.class, mock);
    NpdRfqStatusBatch batch = new NpdRfqStatusBatch();
    System.runAs(runningUser) {
      Test.startTest();
      batch.execute(null, scope);
      Test.stopTest();
    }
    return batch;
  }

  // ---------------------------------------------------------------- stage and status updates

  @IsTest
  static void feasibilityStudyAdvancesToUnderCostingWhenEveryFeasibilityMatches() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    Assert.areEqual(
      FS,
      opp.StageName,
      'Test data: the flow starts NPD Opportunities in Feasibility Study'
    );
    Datetime before = Datetime.now().addMinutes(-1);
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          opp,
          'Feasibility in Progress',
          new List<String>{ 'Completed', 'completed' }
        )
      }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Opportunity after = reload(opp.Id);
    Assert.areEqual(
      UC,
      after.StageName,
      'Stage follows the furthest stage the rules reach'
    );
    Assert.areEqual(
      'Feasibility in Progress',
      after.SAP_RFQ_Status__c,
      'RFQ_STATUS text is stored'
    );
    Assert.isTrue(
      after.SAP_Status_Last_Synced__c >= before,
      'Sync timestamp is stamped'
    );
    Assert.areEqual(1, mock.apiCalls, 'One callout per execute');
    Assert.areEqual(1, batch.processed);
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(1, batch.stageChanged);
    Assert.areEqual(0, batch.noRuleMatch);
    Assert.areEqual(0, batch.updateFailures);
  }

  @IsTest
  static void oneUnfinishedFeasibilityKeepsTheStageAtTheNearerReachedStage() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          opp,
          'Feasibility in Progress',
          new List<String>{ 'Completed', 'In Progress' }
        )
      }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Assert.areEqual(
      FS,
      reload(opp.Id).StageName,
      'The slowest feasibility decides'
    );
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(0, batch.stageChanged);
  }

  @IsTest
  static void sameTargetStageStampsStatusWithoutCountingAStageChange() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{ sapRow(opp, 'Feasibility in Progress') }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Opportunity after = reload(opp.Id);
    Assert.areEqual(
      FS,
      after.StageName,
      'Target Feasibility Study = current stage'
    );
    Assert.areEqual('Feasibility in Progress', after.SAP_RFQ_Status__c);
    Assert.isNotNull(after.SAP_Status_Last_Synced__c);
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(0, batch.stageChanged, 'No stage change counted');
    Assert.areEqual(0, batch.noRuleMatch);
  }

  @IsTest
  static void rowWithoutAReachedStageStampsStatusAndCountsNoRuleMatch() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{ NpdRfqStatusTestData.ruleUnderCosting() }
    );
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{ sapRow(opp, 'Feasibility in Progress') }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Opportunity after = reload(opp.Id);
    Assert.areEqual(
      FS,
      after.StageName,
      'No rule stage reached: stage unchanged'
    );
    Assert.areEqual(
      'Feasibility in Progress',
      after.SAP_RFQ_Status__c,
      'Status is still stamped'
    );
    Assert.isNotNull(after.SAP_Status_Last_Synced__c);
    Assert.areEqual(1, batch.noRuleMatch);
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(0, batch.stageChanged);
  }

  @IsTest
  static void inactiveRulesAreNotApplied() {
    // The shipped Under Costing rule style, switched off: only Feasibility Study counts
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.rule(
          UC,
          'Feasibility',
          'FEASB_STATUS',
          'Completed',
          false
        )
      }
    );
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          opp,
          'Feasibility in Progress',
          new List<String>{ 'Completed' }
        )
      }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Assert.areEqual(FS, reload(opp.Id).StageName, 'Inactive rule is ignored');
    Assert.areEqual(0, batch.stageChanged);
  }

  @IsTest
  static void closedStageOtherThanHoldAndDroppedIsNeverSetFromSap() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.rule('Commercialized', 'RFQ', 'RFQ_ID', '*', true)
      }
    );
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ sapRow(opp, 'Commercialized') })
    );

    Opportunity after = reload(opp.Id);
    Assert.areEqual(FS, after.StageName, 'SAP never closes an Opportunity');
    Assert.areEqual(
      'Commercialized',
      after.SAP_RFQ_Status__c,
      'Status is still stamped'
    );
    Assert.areEqual(1, batch.noRuleMatch);
    Assert.areEqual(0, batch.stageChanged);
  }

  @IsTest
  static void samplingOpportunityIsNotMovedBackwards() {
    useDefaultRules();
    Opportunity opp = one('Batch Sampling 1');
    Assert.areEqual(SAMPLING, opp.StageName, 'Test data');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          opp,
          'Business Awarded',
          new List<String>{ 'Completed' }
        )
      }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Opportunity after = reload(opp.Id);
    Assert.areEqual(
      SAMPLING,
      after.StageName,
      'Under Costing is behind Sampling: users own the later stages'
    );
    Assert.areEqual(
      'Business Awarded',
      after.SAP_RFQ_Status__c,
      'Status is still stamped'
    );
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(0, batch.stageChanged);
    Assert.areEqual(0, batch.noRuleMatch);
  }

  @IsTest
  static void sapStatusHoldSetsHold() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleHold()
      }
    );
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ sapRow(opp, 'Hold') })
    );

    Opportunity after = reload(opp.Id);
    Assert.areEqual(HOLD, after.StageName, 'SAP sets Hold');
    Assert.areEqual('Hold', after.SAP_RFQ_Status__c);
    Assert.areEqual(1, batch.stageChanged);
  }

  @IsTest
  static void sapStatusRfqDroppedSetsRfqDropped() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleRfqDropped()
      }
    );
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ sapRow(opp, 'RFQ Dropped') })
    );

    Assert.areEqual(DROPPED, reload(opp.Id).StageName, 'SAP sets RFQ Dropped');
    Assert.areEqual(1, batch.stageChanged);
  }

  @IsTest
  static void rfqDroppedBeatsHoldWhenBothAreReached() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleHold(),
        NpdRfqStatusTestData.rule(DROPPED, 'RFQ', 'RFQ_STATUS', 'Hold', true)
      }
    );
    Opportunity opp = one('Batch NPD 1');

    runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ sapRow(opp, 'Hold') })
    );

    Assert.areEqual(
      DROPPED,
      reload(opp.Id).StageName,
      'Dropped wins over Hold'
    );
  }

  // 'Batch Hold 1' / 'Batch Dropped 1' are created in @TestSetup: a stage change in the test method itself
  // would run the Opportunity automation outside Test.startTest() and share its governor limits.
  @IsTest
  static void holdOpportunityIsReopenedWhenSapNoLongerReportsHold() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleHold()
      }
    );
    Opportunity opp = one('Batch Hold 1');
    Assert.areEqual(HOLD, opp.StageName, 'Test data');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{ sapRow(opp, 'Feasibility in Progress') }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Opportunity after = reload(opp.Id);
    Assert.areEqual(
      FS,
      after.StageName,
      'SAP owns Hold: the reached open stage is applied'
    );
    Assert.areEqual('Feasibility in Progress', after.SAP_RFQ_Status__c);
    Assert.areEqual(1, batch.stageChanged);
  }

  @IsTest
  static void holdOpportunityStaysWhenSapStillReportsHold() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleHold()
      }
    );
    Opportunity opp = one('Batch Hold 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ sapRow(opp, 'Hold') })
    );

    Assert.areEqual(HOLD, reload(opp.Id).StageName);
    Assert.areEqual(0, batch.stageChanged, 'Same target: no stage change');
    Assert.areEqual(1, batch.updated);
  }

  @IsTest
  static void rfqDroppedOpportunityStaysWhenOnlyTheFeasibilityRuleIsActive() {
    // Hold / RFQ Dropped rules ship inactive: SAP's drop cannot be recognised, so the stage is not guessed
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy()
      }
    );
    Opportunity opp = one('Batch Dropped 1');
    Assert.areEqual(DROPPED, opp.StageName, 'Test data');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{ sapRow(opp, 'Feasibility in Progress') }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Opportunity after = reload(opp.Id);
    Assert.areEqual(
      DROPPED,
      after.StageName,
      'Not re-opened without an active RFQ Dropped rule'
    );
    Assert.areEqual(
      'Feasibility in Progress',
      after.SAP_RFQ_Status__c,
      'Status is still stamped'
    );
    Assert.isNotNull(after.SAP_Status_Last_Synced__c);
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(0, batch.stageChanged);
    Assert.areEqual(
      0,
      batch.noRuleMatch,
      'A target exists; only the move is withheld'
    );
  }

  @IsTest
  static void rfqDroppedOpportunityIsReopenedWhenTheRfqDroppedRuleIsActive() {
    useRules(
      new List<NPD_Stage_Rule__mdt>{
        NpdRfqStatusTestData.ruleFeasibilityStudy(),
        NpdRfqStatusTestData.ruleRfqDropped()
      }
    );
    Opportunity opp = one('Batch Dropped 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{ sapRow(opp, 'Feasibility in Progress') }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Assert.areEqual(
      FS,
      reload(opp.Id).StageName,
      'SAP no longer reports a drop: re-opened'
    );
    Assert.areEqual(1, batch.stageChanged);
  }

  @IsTest
  static void severalOpportunitiesShareOneCalloutAndEachGetsItsOwnOutcome() {
    useDefaultRules();
    Opportunity first = one('Batch NPD 1');
    Opportunity second = one('Batch NPD 2');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          first,
          'Feasibility in Progress',
          new List<String>{ 'Completed' }
        ),
        sapRowWithFeasibilities(
          second,
          'Feasibility in Progress',
          new List<String>{ 'In Progress' }
        )
      }
    );

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ first, second },
      mock
    );

    Assert.areEqual(UC, reload(first.Id).StageName);
    Assert.areEqual(FS, reload(second.Id).StageName);
    Assert.areEqual(1, mock.apiCalls, 'One callout covers both Opportunities');
    Assert.areEqual(2, batch.updated);
    Assert.areEqual(1, batch.stageChanged);
    Map<String, Object> sent = (Map<String, Object>) JSON.deserializeUntyped(
      mock.lastBody
    );
    List<Object> items = (List<Object>) ((Map<String, Object>) sent.get(
        'IT_FILTER'
      ))
      .get('item');
    Assert.areEqual(2, items.size(), 'Multi-item IT_FILTER');
  }

  // ---------------------------------------------------------------- status text

  @IsTest
  static void longStatusTextIsTruncatedTo60Characters() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ sapRow(opp, 'X'.repeat(70)) })
    );

    Assert.areEqual('X'.repeat(60), reload(opp.Id).SAP_RFQ_Status__c);
    Assert.areEqual(1, batch.updated, 'No field-length error');
    Assert.areEqual(0, batch.updateFailures);
  }

  @IsTest
  static void paddedStatusTextIsTrimmed() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');

    runExecute(
      new List<Opportunity>{ opp },
      okMock(
        new List<Map<String, Object>>{ sapRow(opp, '   Business Awarded  ') }
      )
    );

    Assert.areEqual('Business Awarded', reload(opp.Id).SAP_RFQ_Status__c);
  }

  // ---------------------------------------------------------------- rows that carry no status / belong elsewhere

  @IsTest
  static void rowWithOnlyAMessageDoesNotStampAnything() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    Map<String, Object> messageRow = NpdRfqStatusTestData.row(
      '000' + opp.SAP_RFQ_Number__c,
      null,
      null
    );
    messageRow.put('MESSAGE', 'RFQ details not found in SAP');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ messageRow })
    );

    Opportunity after = reload(opp.Id);
    Assert.isNull(after.SAP_RFQ_Status__c, 'No status to stamp');
    Assert.isNull(
      after.SAP_Status_Last_Synced__c,
      'No timestamp without a status'
    );
    Assert.areEqual(FS, after.StageName);
    Assert.areEqual(1, batch.noSapRow);
    Assert.areEqual(0, batch.updated);
  }

  @IsTest
  static void missingRowCountsAsNoSapRowAndUpdatesNothing() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>())
    );

    Opportunity after = reload(opp.Id);
    Assert.isNull(after.SAP_RFQ_Status__c);
    Assert.areEqual(FS, after.StageName);
    Assert.areEqual(1, batch.noSapRow);
    Assert.areEqual(0, batch.updated);
  }

  @IsTest
  static void rowWithBlankCodeAndNameIsAccepted() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    Map<String, Object> noCodeRow = NpdRfqStatusTestData.row(
      '000' + opp.SAP_RFQ_Number__c,
      'Feasibility in Progress',
      null
    );

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ noCodeRow })
    );

    Assert.areEqual(
      'Feasibility in Progress',
      reload(opp.Id).SAP_RFQ_Status__c
    );
    Assert.areEqual(0, batch.rfqMismatch);
    Assert.areEqual(1, batch.updated);
  }

  @IsTest
  static void rowOfAnotherOpportunityIsSkippedAndLogged() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    Map<String, Object> otherRow = NpdRfqStatusTestData.row(
      '000' + opp.SAP_RFQ_Number__c,
      'Feasibility in Progress',
      '006F700000IGvDtIAL' // record Id of an Opportunity in another org
    );

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      okMock(new List<Map<String, Object>>{ otherRow })
    );

    Opportunity after = reload(opp.Id);
    Assert.areEqual(FS, after.StageName, 'Stage untouched');
    Assert.isNull(after.SAP_RFQ_Status__c, 'Status untouched');
    Assert.areEqual(1, batch.rfqMismatch);
    Assert.areEqual(0, batch.updated);
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusBatch');
    Assert.areEqual(1, logs.size(), 'One Error_Log__c row');
    Assert.areEqual('RfqMismatch', logs[0].ExceptionType__c);
    Assert.areEqual(String.valueOf(opp.Id), logs[0].RelatedToId__c);
  }

  // ---------------------------------------------------------------- failures

  @IsTest
  static void nonOkHttpStatusUpdatesNothingAndCountsCalloutFailures() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      new NpdRfqStatusTestData.RfqMock(500, 'boom')
    );

    Opportunity after = reload(opp.Id);
    Assert.isNull(after.SAP_RFQ_Status__c);
    Assert.areEqual(FS, after.StageName);
    Assert.areEqual(1, batch.calloutFailures);
    Assert.areEqual(0, batch.updated);
    Assert.areEqual(
      1,
      NpdRfqStatusTestData.logs('NpdRfqStatusService').size(),
      'The service logged the HTTP failure'
    );
  }

  @IsTest
  static void tokenFailureCountsAsCalloutFailure() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());
    mock.tokenStatus = 401;

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Assert.areEqual(1, batch.calloutFailures);
    Assert.areEqual(0, mock.apiCalls);
    Assert.isNull(reload(opp.Id).SAP_RFQ_Status__c);
  }

  @IsTest
  static void sapReturnTypeEIsLoggedAndCountsCalloutFailures() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = new NpdRfqStatusTestData.RfqMock(
      200,
      NpdRfqStatusTestData.returnBody(
        'E',
        'No search value given',
        new List<Map<String, Object>>()
      )
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Assert.isNull(reload(opp.Id).SAP_RFQ_Status__c);
    Assert.areEqual(1, batch.calloutFailures);
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusBatch');
    Assert.areEqual(1, logs.size());
    Assert.areEqual('execute', logs[0].MethodName__c);
    Assert.isTrue(
      logs[0].ErrorMessage__c.contains('No search value given'),
      logs[0].ErrorMessage__c
    );
    Assert.areEqual(String.valueOf(opp.Id), logs[0].RelatedToId__c);
  }

  @IsTest
  static void failedUpdateIsLoggedWhileOtherOpportunitiesSave() {
    // A record deleted after start() cannot be saved; allOrNone = false keeps the rest
    useDefaultRules();
    Opportunity bad = one('Batch NPD 1');
    Opportunity good = one('Batch NPD 2');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          bad,
          'Feasibility in Progress',
          new List<String>{ 'Completed' }
        ),
        sapRowWithFeasibilities(
          good,
          'Feasibility in Progress',
          new List<String>{ 'Completed' }
        )
      }
    );
    delete new Opportunity(Id = bad.Id);

    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ bad, good },
      mock
    );

    Assert.areEqual(UC, reload(good.Id).StageName, 'The other record saved');
    Assert.areEqual(1, batch.updateFailures);
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(1, batch.stageChanged);
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusBatch');
    Assert.areEqual(
      1,
      logs.size(),
      'One Error_Log__c row for the failed update'
    );
    Assert.areEqual('DmlException', logs[0].ExceptionType__c);
    Assert.areEqual(String.valueOf(bad.Id), logs[0].RelatedToId__c);
  }

  @IsTest
  static void nonExemptUserRunningTheBatchHitsTheStageRule() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');

    NpdRfqStatusBatch batch = runExecuteAs(
      new List<Opportunity>{ opp },
      okMock(
        new List<Map<String, Object>>{
          sapRowWithFeasibilities(
            opp,
            'Feasibility in Progress',
            new List<String>{ 'Completed' }
          )
        }
      ),
      NpdRfqStatusTestData.getUser(TAG_STANDARD)
    );

    Assert.areEqual(
      FS,
      reload(opp.Id).StageName,
      'The rule blocks the stage move'
    );
    Assert.areEqual(1, batch.updateFailures);
    List<Error_Log__c> logs = NpdRfqStatusTestData.logs('NpdRfqStatusBatch');
    Assert.areEqual(1, logs.size());
    Assert.isTrue(
      logs[0].ErrorMessage__c.contains(LOCK_MESSAGE),
      logs[0].ErrorMessage__c
    );
  }

  // ---------------------------------------------------------------- rules and stages source

  @IsTest
  static void realRulesAndStagesAreUsedWhenThereIsNoOverride() {
    NpdRfqStatusBatch.rulesOverride = null;
    NpdRfqStatusBatch.stagesOverride = null;
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(
      new List<Map<String, Object>>{
        sapRowWithFeasibilities(
          opp,
          'Feasibility in Progress',
          new List<String>{ 'In Progress' }
        )
      }
    );

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    // Whatever the deployed rules say, the run must complete and store the SAP status (no specific rows asserted)
    Assert.areEqual(1, batch.processed);
    Assert.areEqual(1, batch.updated);
    Assert.areEqual(0, batch.updateFailures);
    Assert.areEqual(
      'Feasibility in Progress',
      reload(opp.Id).SAP_RFQ_Status__c
    );
    for (NPD_Stage_Rule__mdt rule : NpdRfqStatusBatch.activeRules()) {
      Assert.isTrue(rule.Active__c, 'Only active rules are returned');
    }
    Assert.isFalse(
      NpdRfqStatusBatch.activeStages().isEmpty(),
      'Active OpportunityStages are read'
    );
  }

  @IsTest
  static void overridesReplaceTheRulesAndStages() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleHold()
    };
    useRules(rules);

    Assert.areEqual(1, NpdRfqStatusBatch.activeRules().size());
    Assert.areEqual(HOLD, NpdRfqStatusBatch.activeRules()[0].Stage__c);
    Assert.isTrue(NpdRfqStatusBatch.activeStages().containsKey(SAMPLING));
  }

  // ---------------------------------------------------------------- scope handling

  @IsTest
  static void executeSkipsOpportunitiesWithoutRfqNumberAndMakesNoCallout() {
    useDefaultRules();
    Opportunity opp = one('Batch NoRfq 1');
    NpdRfqStatusTestData.RfqMock mock = okMock(new List<Map<String, Object>>());

    NpdRfqStatusBatch batch = runExecute(new List<Opportunity>{ opp }, mock);

    Assert.areEqual(0, batch.processed);
    Assert.areEqual(
      0,
      mock.tokenCalls + mock.apiCalls,
      'No callout for an empty scope'
    );
  }

  // ---------------------------------------------------------------- start / finish / full run

  @IsTest
  static void startQueryTakesOpenAndSapOwnedNpdOpportunitiesWithAnRfqNumber() {
    Set<Id> picked = new Set<Id>();
    Database.QueryLocatorIterator it = new NpdRfqStatusBatch()
      .start(null)
      .iterator();
    while (it.hasNext()) {
      picked.add(((Opportunity) it.next()).Id);
    }

    for (
      Opportunity o : scopeOf(
        new Set<String>{
          'Batch NPD 1',
          'Batch NPD 2',
          'Batch NPD 3',
          'Batch NPD 4',
          'Batch NPD 5',
          'Batch NPD 6'
        }
      )
    ) {
      Assert.isTrue(
        picked.contains(o.Id),
        'Open NPD with RFQ is picked: ' + o.Name
      );
    }
    Assert.isTrue(
      picked.contains(one('Batch Sampling 1').Id),
      'Open NPD in a user stage is picked'
    );
    Assert.isTrue(
      picked.contains(one('Batch Hold 1').Id),
      'Hold is picked: SAP can move it on'
    );
    Assert.isTrue(
      picked.contains(one('Batch Dropped 1').Id),
      'RFQ Dropped is picked: SAP can move it on'
    );
    Assert.isFalse(
      picked.contains(one('Batch Commercialized 1').Id),
      'Other closed stages are excluded'
    );
    Assert.isFalse(
      picked.contains(one('Batch NoRfq 1').Id),
      'Blank RFQ number is excluded'
    );
    Assert.isFalse(
      picked.contains(one('Batch EPA').Id),
      'Non-NPD record type is excluded'
    );
  }

  @IsTest
  static void finishLogsASummaryWhenThereWereFailures() {
    useDefaultRules();
    Opportunity opp = one('Batch NPD 1');
    NpdRfqStatusBatch batch = runExecute(
      new List<Opportunity>{ opp },
      new NpdRfqStatusTestData.RfqMock(500, 'boom')
    );

    batch.finish(null);

    List<Error_Log__c> finishLogs = [
      SELECT ErrorMessage__c
      FROM Error_Log__c
      WHERE ClassName__c = 'NpdRfqStatusBatch' AND MethodName__c = 'finish'
    ];
    Assert.areEqual(1, finishLogs.size());
    Assert.isTrue(
      finishLogs[0].ErrorMessage__c.contains('processed=1'),
      finishLogs[0].ErrorMessage__c
    );
    Assert.isTrue(
      finishLogs[0].ErrorMessage__c.contains('calloutFailures=1'),
      finishLogs[0].ErrorMessage__c
    );
  }

  @IsTest
  static void finishWithoutFailuresLogsNothing() {
    new NpdRfqStatusBatch().finish(null);

    Assert.areEqual(0, NpdRfqStatusTestData.logs('NpdRfqStatusBatch').size());
  }

  @IsTest
  static void executeBatchRunsStartExecuteAndFinishEndToEnd() {
    useDefaultRules();
    List<Opportunity> pool = [
      SELECT Id, Opportunity_Id__c, SAP_RFQ_Number__c
      FROM Opportunity
      WHERE
        Name LIKE 'Batch NPD %'
        OR Name IN ('Batch Hold 1', 'Batch Dropped 1')
    ];
    Assert.areEqual(8, pool.size(), 'Test data: 6 open + Hold + RFQ Dropped');
    List<Map<String, Object>> rows = new List<Map<String, Object>>();
    for (Opportunity o : pool) {
      rows.add(
        sapRowWithFeasibilities(
          o,
          'Feasibility in Progress',
          new List<String>{ 'Completed' }
        )
      );
    }
    Test.setMock(HttpCalloutMock.class, okMock(rows));

    System.runAs(admin()) {
      Test.startTest();
      Database.executeBatch(new NpdRfqStatusBatch(), 200);
      Test.stopTest();
    }

    Assert.areEqual(
      6,
      [
        SELECT COUNT()
        FROM Opportunity
        WHERE
          Name LIKE 'Batch NPD %'
          AND StageName = :UC
          AND SAP_RFQ_Status__c = 'Feasibility in Progress'
      ],
      'Open Opportunities were synced and moved to the stage the rules reach'
    );
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM Opportunity
        WHERE
          Name IN ('Batch Hold 1', 'Batch Dropped 1')
          AND StageName IN (:HOLD, :DROPPED)
          AND SAP_RFQ_Status__c = 'Feasibility in Progress'
      ],
      'Hold / RFQ Dropped are synced but not re-opened without active Hold / RFQ Dropped rules'
    );
    Assert.areEqual(
      'Commercialized',
      one('Batch Commercialized 1').StageName,
      'Other closed Opportunities are not touched'
    );
    Assert.areEqual(
      SAMPLING,
      one('Batch Sampling 1').StageName,
      'No SAP row: untouched'
    );
  }

  // ---------------------------------------------------------------- new NPD Opportunity (before-save flow)

  @IsTest
  static void newNpdOpportunityStartsInFeasibilityStudyWithStatusNa() {
    Account acct = [
      SELECT Id
      FROM Account
      WHERE Name = 'Npd Batch Account'
      LIMIT 1
    ];
    Opportunity fresh = NpdRfqStatusTestData.buildNpdOpp(
      acct,
      'Batch Fresh',
      null
    );
    fresh.Status__c = null; // the flow, not the creator, sets 'NA'

    System.runAs(admin()) {
      Test.startTest();
      insert fresh;
      Test.stopTest();
    }

    Opportunity after = reload(fresh.Id);
    Assert.areEqual(
      FS,
      after.StageName,
      'Flow: new NPD Opportunity starts in Feasibility Study'
    );
    Assert.areEqual('NA', after.Status__c, 'Flow: status NA');
  }

  // ---------------------------------------------------------------- NPD_Stage_Locked_To_SAP validation rule

  private static Database.SaveResult changeStageAs(
    User u,
    Id oppId,
    String newStage
  ) {
    Database.SaveResult result;
    Test.startTest();
    System.runAs(u) {
      result = Database.update(
        new Opportunity(Id = oppId, StageName = newStage),
        false
      );
    }
    Test.stopTest();
    return result;
  }

  @IsTest
  static void ruleAllowsNonAdminToMoveBetweenSamplingAndCommercialized() {
    Opportunity opp = one('Batch RuleSampling 1');
    Assert.areEqual(SAMPLING, opp.StageName, 'Test data');

    Database.SaveResult result = changeStageAs(
      NpdRfqStatusTestData.getUser(TAG_STANDARD),
      opp.Id,
      NpdRfqStatusTestData.STAGE_RESAMPLING
    );

    Assert.isTrue(
      result.isSuccess(),
      'Sampling -> Re-sampling is a user move: ' + result.getErrors()
    );
    Assert.areEqual(
      NpdRfqStatusTestData.STAGE_RESAMPLING,
      reload(opp.Id).StageName
    );
  }

  @IsTest
  static void ruleBlocksNonAdminFromMovingToASapDrivenStage() {
    Opportunity opp = one('Batch Rule 1');

    Database.SaveResult result = changeStageAs(
      NpdRfqStatusTestData.getUser(TAG_STANDARD),
      opp.Id,
      UC
    );

    Assert.isFalse(result.isSuccess(), 'Under Costing is set from SAP');
    Assert.isTrue(
      result.getErrors()[0].getMessage().contains(LOCK_MESSAGE),
      result.getErrors()[0].getMessage()
    );
    Assert.areEqual(FS, reload(opp.Id).StageName);
  }

  @IsTest
  static void ruleBlocksNonAdminFromSettingHold() {
    Opportunity opp = one('Batch Rule 1');

    Database.SaveResult result = changeStageAs(
      NpdRfqStatusTestData.getUser(TAG_STANDARD),
      opp.Id,
      HOLD
    );

    Assert.isFalse(result.isSuccess(), 'Hold is set in SAP, not manually');
    Assert.isTrue(
      result.getErrors()[0].getMessage().contains(LOCK_MESSAGE),
      result.getErrors()[0].getMessage()
    );
    Assert.areEqual(FS, reload(opp.Id).StageName);
  }

  @IsTest
  static void ruleBlocksNonAdminFromSettingRfqDropped() {
    Opportunity opp = one('Batch Rule 1');

    Database.SaveResult result = changeStageAs(
      NpdRfqStatusTestData.getUser(TAG_STANDARD),
      opp.Id,
      DROPPED
    );

    Assert.isFalse(
      result.isSuccess(),
      'RFQ Dropped is set in SAP, not manually'
    );
    Assert.areEqual(FS, reload(opp.Id).StageName);
  }

  @IsTest
  static void ruleBlocksNonAdminFromResumingFromHold() {
    Opportunity opp = one('Batch RuleHold 1');
    Assert.areEqual(HOLD, opp.StageName, 'Test data');

    Database.SaveResult result = changeStageAs(
      NpdRfqStatusTestData.getUser(TAG_STANDARD),
      opp.Id,
      SAMPLING
    );

    Assert.isFalse(
      result.isSuccess(),
      'Resuming from Hold is done by SAP, even into a user stage'
    );
    Assert.areEqual(HOLD, reload(opp.Id).StageName);
  }

  @IsTest
  static void ruleAllowsSystemAdministratorToChangeTheStage() {
    Opportunity opp = one('Batch Rule 2');

    Database.SaveResult result = changeStageAs(admin(), opp.Id, UC);

    Assert.isTrue(result.isSuccess(), 'Admin is exempt: ' + result.getErrors());
    Assert.areEqual(UC, reload(opp.Id).StageName);
  }

  @IsTest
  static void ruleDoesNotAffectNonNpdOpportunities() {
    Opportunity epa = one('Batch EPA');
    Database.SaveResult result;
    Test.startTest();
    System.runAs(NpdRfqStatusTestData.getUser(TAG_STANDARD)) {
      // Quote + 'Pricing Approved' avoids the flow branch that auto-creates a Quote (Quote + 'Pricing')
      result = Database.update(
        new Opportunity(
          Id = epa.Id,
          StageName = 'Quote',
          Status__c = 'Pricing Approved'
        ),
        false
      );
    }
    Test.stopTest();

    Assert.isTrue(
      result.isSuccess(),
      'Non-NPD stage change is not blocked: ' + result.getErrors()
    );
    Assert.areEqual('Quote', reload(epa.Id).StageName);
  }

  @IsTest
  static void ruleAllowsNonStageEditsByNonAdmin() {
    Opportunity opp = one('Batch Rule 1');
    Database.SaveResult result;
    Test.startTest();
    System.runAs(NpdRfqStatusTestData.getUser(TAG_STANDARD)) {
      result = Database.update(
        new Opportunity(Id = opp.Id, Name = 'Batch Rule 1 renamed'),
        false
      );
    }
    Test.stopTest();

    Assert.isTrue(
      result.isSuccess(),
      'Only stage changes are locked: ' + result.getErrors()
    );
  }
}