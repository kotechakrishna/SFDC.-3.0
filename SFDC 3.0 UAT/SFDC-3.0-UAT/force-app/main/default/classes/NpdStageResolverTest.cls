// Tests for NpdStageResolver: pure logic (no DML), rules are built in memory (NPD_Stage_Rule__mdt rows cannot be
// inserted in tests) and stages come from NpdRfqStatusTestData.stages(). One behaviour per test.
@IsTest
private class NpdStageResolverTest {
  private static final String FS = NpdRfqStatusTestData.STAGE_FEASIBILITY_STUDY;
  private static final String UC = NpdRfqStatusTestData.STAGE_UNDER_COSTING;
  private static final String PN = NpdRfqStatusTestData.STAGE_PRICE_NEGOTIATION;
  private static final String SAMPLING = NpdRfqStatusTestData.STAGE_SAMPLING;
  private static final String HOLD = NpdRfqStatusTestData.STAGE_HOLD;
  private static final String DROPPED = NpdRfqStatusTestData.STAGE_RFQ_DROPPED;

  // ---------------------------------------------------------------- helpers

  private static Map<String, NpdStageResolver.StageInfo> stages() {
    return NpdRfqStatusTestData.stages();
  }

  private static NpdRfqStatusWrapper.RfqStatus sapRow(
    String rfqId,
    String rfqStatus
  ) {
    NpdRfqStatusWrapper.RfqStatus r = new NpdRfqStatusWrapper.RfqStatus();
    r.RFQ_ID = rfqId;
    r.RFQ_STATUS = rfqStatus;
    return r;
  }

  private static NpdRfqStatusWrapper.Feasibility feas(
    String feasbStatus,
    String costStatus,
    String decoCostStatus
  ) {
    NpdRfqStatusWrapper.Feasibility f = new NpdRfqStatusWrapper.Feasibility();
    f.FEASB_STATUS = feasbStatus;
    f.COST_STATUS = costStatus;
    f.DECO_COST_STATUS = decoCostStatus;
    return f;
  }

  private static NpdRfqStatusWrapper.RfqStatus withFeasibilities(
    NpdRfqStatusWrapper.RfqStatus row,
    List<NpdRfqStatusWrapper.Feasibility> items
  ) {
    row.FEASIBILITY = new NpdRfqStatusWrapper.FeasibilityTable();
    row.FEASIBILITY.item = items;
    return row;
  }

  private static NpdRfqStatusWrapper.RfqStatus rowWithFeasb(
    List<String> statuses
  ) {
    List<NpdRfqStatusWrapper.Feasibility> items = new List<NpdRfqStatusWrapper.Feasibility>();
    for (String status : statuses) {
      items.add(feas(status, null, null));
    }
    return withFeasibilities(
      sapRow('2025030001', 'Feasibility in Progress'),
      items
    );
  }

  private static NpdRfqStatusWrapper.RfqStatus rowWithFeasb(String status) {
    return rowWithFeasb(new List<String>{ status });
  }

  private static List<NPD_Stage_Rule__mdt> ruleList(NPD_Stage_Rule__mdt first) {
    return new List<NPD_Stage_Rule__mdt>{ first };
  }

  private static String target(
    List<NPD_Stage_Rule__mdt> rules,
    NpdRfqStatusWrapper.RfqStatus row
  ) {
    return NpdStageResolver.targetStage(rules, row, stages());
  }

  // Two rules of Price Negotiation: costing and (only when decoration is required) decoration costing
  private static List<NPD_Stage_Rule__mdt> priceNegotiationRules() {
    return new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(
        PN,
        'Feasibility',
        'COST_STATUS',
        'Completed;Approved',
        true
      ),
      NpdRfqStatusTestData.ruleWhen(
        NpdRfqStatusTestData.rule(
          PN,
          'Feasibility',
          'DECO_COST_STATUS',
          'Completed;Approved',
          true
        ),
        'DECO_REQ',
        'Y;X'
      )
    };
  }

  private static NpdRfqStatusWrapper.RfqStatus priceNegotiationRow(
    String decoReq,
    String decoCostStatus
  ) {
    NpdRfqStatusWrapper.RfqStatus row = withFeasibilities(
      sapRow('2025030001', 'Business Awarded'),
      new List<NpdRfqStatusWrapper.Feasibility>{
        feas('Completed', 'Completed', decoCostStatus)
      }
    );
    row.DECO_REQ = decoReq;
    return row;
  }

  // ---------------------------------------------------------------- targetStage: RFQ level

  @IsTest
  static void wildcardOnRfqIdIsReachedWhenAnRfqIdExists() {
    Assert.areEqual(
      FS,
      target(
        ruleList(NpdRfqStatusTestData.ruleFeasibilityStudy()),
        sapRow('2025030001', null)
      )
    );
  }

  @IsTest
  static void wildcardOnRfqIdIsNotReachedWhenRfqIdIsBlank() {
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.ruleFeasibilityStudy()),
        sapRow('  ', 'Hold')
      ),
      'A blank RFQ_ID is not "any non-blank value"'
    );
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.ruleFeasibilityStudy()),
        sapRow(null, 'Hold')
      )
    );
  }

  @IsTest
  static void rfqLevelValueMatchIgnoresCaseAndSurroundingSpaces() {
    List<NPD_Stage_Rule__mdt> rules = ruleList(
      NpdRfqStatusTestData.rule(
        UC,
        'RFQ',
        'RFQ_STATUS',
        'Business Awarded',
        true
      )
    );

    Assert.areEqual(UC, target(rules, sapRow('1', '  bUSINESS awarded  ')));
  }

  @IsTest
  static void rfqLevelMultiValueListMatchesAnyEntry() {
    List<NPD_Stage_Rule__mdt> rules = ruleList(
      NpdRfqStatusTestData.rule(UC, 'RFQ', 'DRAW_REQ', 'Y;X', true)
    );
    NpdRfqStatusWrapper.RfqStatus rowX = sapRow('1', 'Business Awarded');
    rowX.DRAW_REQ = 'x';
    NpdRfqStatusWrapper.RfqStatus rowN = sapRow('1', 'Business Awarded');
    rowN.DRAW_REQ = 'N';

    Assert.areEqual(
      UC,
      target(rules, rowX),
      'Second entry of the list matches'
    );
    Assert.isNull(target(rules, rowN), 'Value not in the list');
  }

  @IsTest
  static void rfqLevelValueListEntriesAreTrimmed() {
    List<NPD_Stage_Rule__mdt> rules = ruleList(
      NpdRfqStatusTestData.rule(
        UC,
        'RFQ',
        'RFQ_STATUS',
        ' Completed ;  Approved ',
        true
      )
    );

    Assert.areEqual(UC, target(rules, sapRow('1', 'Approved')));
  }

  @IsTest
  static void unknownSapFieldIsNotSatisfied() {
    // FEAS_DATE / a made-up name are not whitelisted: getValue -> null -> not satisfied
    Assert.isNull(
      target(
        ruleList(
          NpdRfqStatusTestData.rule(FS, 'RFQ', 'NOT_A_SAP_FIELD', '*', true)
        ),
        sapRow('1', 'x')
      )
    );
  }

  @IsTest
  static void unknownLevelIsIgnored() {
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.rule(FS, 'Header', 'RFQ_ID', '*', true)),
        sapRow('1', 'x')
      )
    );
  }

  @IsTest
  static void inactiveRuleIsIgnored() {
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.rule(FS, 'RFQ', 'RFQ_ID', '*', false)),
        sapRow('1', 'x')
      )
    );
  }

  @IsTest
  static void ruleForAStageThatIsNotInTheStageMapIsIgnored() {
    Assert.isNull(
      target(
        ruleList(
          NpdRfqStatusTestData.rule('Not A Stage', 'RFQ', 'RFQ_ID', '*', true)
        ),
        sapRow('1', 'x')
      )
    );
  }

  @IsTest
  static void closedStageOtherThanHoldAndDroppedIsNeverATarget() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule('Commercialized', 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.ruleFeasibilityStudy()
    };

    Assert.areEqual(
      FS,
      target(rules, sapRow('1', 'x')),
      'SAP never sets Commercialized'
    );
    Assert.isNull(
      target(
        ruleList(
          NpdRfqStatusTestData.rule(
            'Commercialized',
            'RFQ',
            'RFQ_ID',
            '*',
            true
          )
        ),
        sapRow('1', 'x')
      )
    );
  }

  // ---------------------------------------------------------------- targetStage: feasibility level

  @IsTest
  static void feasibilityRuleIsReachedWhenAllFeasibilitiesMatch() {
    Assert.areEqual(
      UC,
      target(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb(new List<String>{ 'Completed', 'completed' })
      )
    );
  }

  @IsTest
  static void feasibilityRuleIsNotReachedWhenOneFeasibilityDoesNotMatch() {
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb(new List<String>{ 'Completed', 'In Progress' })
      ),
      'The slowest feasibility decides'
    );
  }

  @IsTest
  static void feasibilityWithBlankValueIsIgnored() {
    Assert.areEqual(
      UC,
      target(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb(new List<String>{ 'Completed', null, '  ' })
      )
    );
  }

  @IsTest
  static void feasibilityRuleWithOnlyBlankValuesDoesNotApply() {
    // Only rule of the stage and not applicable -> the stage has no applicable rule -> not reached
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb(new List<String>{ null, '' })
      )
    );
  }

  @IsTest
  static void feasibilityRuleWithoutFeasibilitiesDoesNotApply() {
    Assert.isNull(
      target(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        sapRow('1', 'Business Awarded')
      )
    );
  }

  // ---------------------------------------------------------------- targetStage: several rules per stage, Applies_When

  @IsTest
  static void stageWithOneUnsatisfiedRuleIsNotReached() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(UC, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.rule(
        UC,
        'RFQ',
        'RFQ_STATUS',
        'Business Awarded',
        true
      )
    };

    Assert.isNull(
      target(rules, sapRow('1', 'Hold')),
      'Both rules must be satisfied'
    );
    Assert.areEqual(UC, target(rules, sapRow('1', 'Business Awarded')));
  }

  @IsTest
  static void stageWithOneNotApplicableAndOneSatisfiedRuleIsReached() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleUnderCosting(), // no feasibility values -> n/a
      NpdRfqStatusTestData.rule(UC, 'RFQ', 'RFQ_ID', '*', true) // satisfied
    };

    Assert.areEqual(UC, target(rules, sapRow('1', 'Business Awarded')));
  }

  @IsTest
  static void appliesWhenMatchingValueMakesTheRuleApplyAndBlockTheStage() {
    // Deco costing is not completed: with DECO_REQ Y or X the second rule applies and fails
    Assert.isNull(
      target(priceNegotiationRules(), priceNegotiationRow('Y', 'In Progress'))
    );
    Assert.isNull(
      target(priceNegotiationRules(), priceNegotiationRow('x', 'In Progress'))
    );
  }

  @IsTest
  static void appliesWhenNonMatchingValueSkipsTheRule() {
    Assert.areEqual(
      PN,
      target(priceNegotiationRules(), priceNegotiationRow('N', 'In Progress')),
      'DECO_REQ N: the decoration rule is skipped, costing alone decides'
    );
  }

  @IsTest
  static void appliesWhenBlankRfqValueSkipsTheRule() {
    Assert.areEqual(
      PN,
      target(priceNegotiationRules(), priceNegotiationRow(null, 'In Progress'))
    );
  }

  @IsTest
  static void appliesWhenFieldWithBlankValuesDoesNotApply() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(
        PN,
        'Feasibility',
        'COST_STATUS',
        'Completed',
        true
      ),
      NpdRfqStatusTestData.ruleWhen(
        NpdRfqStatusTestData.rule(
          PN,
          'Feasibility',
          'DECO_COST_STATUS',
          'Completed',
          true
        ),
        'DECO_REQ',
        null
      )
    };

    Assert.areEqual(
      PN,
      target(rules, priceNegotiationRow('Y', 'In Progress')),
      'Applies_When_Field set but no values: the rule does not apply'
    );
  }

  @IsTest
  static void appliesWhenDecoRequiredAndDecoCostingDoneReachesTheStage() {
    Assert.areEqual(
      PN,
      target(priceNegotiationRules(), priceNegotiationRow('Y', 'Completed'))
    );
  }

  // ---------------------------------------------------------------- targetStage: ordering and priorities

  @IsTest
  static void furthestReachedStageBySortOrderWins() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(PN, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.rule(FS, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.rule(UC, 'RFQ', 'RFQ_ID', '*', true)
    };

    Assert.areEqual(
      PN,
      target(rules, sapRow('1', 'x')),
      'Price Negotiation sorts after Under Costing and Feasibility Study'
    );
  }

  @IsTest
  static void unreachedFurtherStageDoesNotBlockTheNearerReachedStage() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(PN, 'RFQ', 'RFQ_STATUS', 'Never Sent', true),
      NpdRfqStatusTestData.rule(UC, 'RFQ', 'RFQ_ID', '*', true)
    };

    Assert.areEqual(UC, target(rules, sapRow('1', 'x')));
  }

  @IsTest
  static void equalSortOrderIsResolvedAlphabeticallyRegardlessOfRuleOrder() {
    Map<String, NpdStageResolver.StageInfo> tied = new Map<String, NpdStageResolver.StageInfo>{
      'Beta Stage' => new NpdStageResolver.StageInfo('Beta Stage', false, 10),
      'Alpha Stage' => new NpdStageResolver.StageInfo('Alpha Stage', false, 10)
    };
    NPD_Stage_Rule__mdt alpha = NpdRfqStatusTestData.rule(
      'Alpha Stage',
      'RFQ',
      'RFQ_ID',
      '*',
      true
    );
    NPD_Stage_Rule__mdt beta = NpdRfqStatusTestData.rule(
      'Beta Stage',
      'RFQ',
      'RFQ_ID',
      '*',
      true
    );

    Assert.areEqual(
      'Alpha Stage',
      NpdStageResolver.targetStage(
        new List<NPD_Stage_Rule__mdt>{ alpha, beta },
        sapRow('1', 'x'),
        tied
      )
    );
    Assert.areEqual(
      'Alpha Stage',
      NpdStageResolver.targetStage(
        new List<NPD_Stage_Rule__mdt>{ beta, alpha },
        sapRow('1', 'x'),
        tied
      )
    );
  }

  @IsTest
  static void holdBeatsEveryOpenStage() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(PN, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.ruleHold()
    };

    Assert.areEqual(HOLD, target(rules, sapRow('1', 'Hold')));
  }

  @IsTest
  static void rfqDroppedBeatsHold() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(HOLD, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.rule(DROPPED, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.rule(PN, 'RFQ', 'RFQ_ID', '*', true)
    };

    Assert.areEqual(DROPPED, target(rules, sapRow('1', 'x')));
  }

  // ---------------------------------------------------------------- targetStage: null safety

  @IsTest
  static void nullRulesRowOrStagesGiveNoTarget() {
    List<NPD_Stage_Rule__mdt> rules = ruleList(
      NpdRfqStatusTestData.ruleFeasibilityStudy()
    );

    Assert.isNull(
      NpdStageResolver.targetStage(null, sapRow('1', 'x'), stages())
    );
    Assert.isNull(NpdStageResolver.targetStage(rules, null, stages()));
    Assert.isNull(NpdStageResolver.targetStage(rules, sapRow('1', 'x'), null));
    Assert.isNull(
      NpdStageResolver.targetStage(
        new List<NPD_Stage_Rule__mdt>(),
        sapRow('1', 'x'),
        stages()
      )
    );
  }

  @IsTest
  static void nullRuleAndBlankRuleFieldsAreSkipped() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      null,
      NpdRfqStatusTestData.rule(null, 'RFQ', 'RFQ_ID', '*', true),
      NpdRfqStatusTestData.rule(FS, 'RFQ', null, '*', true),
      NpdRfqStatusTestData.rule(FS, 'RFQ', 'RFQ_ID', null, true),
      NpdRfqStatusTestData.rule(FS, 'RFQ', 'RFQ_ID', '*', null)
    };

    Assert.isNull(
      target(rules, sapRow('1', 'x')),
      'Nothing usable: no target, no exception'
    );
  }

  @IsTest
  static void nullFeasibilityTableAndNullItemsAreSafe() {
    List<NPD_Stage_Rule__mdt> rules = ruleList(
      NpdRfqStatusTestData.ruleUnderCosting()
    );
    NpdRfqStatusWrapper.RfqStatus noTable = sapRow('1', 'x');
    NpdRfqStatusWrapper.RfqStatus noItems = sapRow('1', 'x');
    noItems.FEASIBILITY = new NpdRfqStatusWrapper.FeasibilityTable();
    NpdRfqStatusWrapper.RfqStatus nullItem = withFeasibilities(
      sapRow('1', 'x'),
      new List<NpdRfqStatusWrapper.Feasibility>{
        null,
        feas('Completed', null, null)
      }
    );

    Assert.isNull(target(rules, noTable));
    Assert.isNull(target(rules, noItems));
    Assert.areEqual(UC, target(rules, nullItem), 'A null item is skipped');
  }

  // ---------------------------------------------------------------- shouldMove

  @IsTest
  static void shouldMoveIsFalseForNullBlankOrUnknownTarget() {
    Assert.isFalse(NpdStageResolver.shouldMove(FS, null, stages()));
    Assert.isFalse(NpdStageResolver.shouldMove(FS, '  ', stages()));
    Assert.isFalse(NpdStageResolver.shouldMove(FS, 'Not A Stage', stages()));
    Assert.isFalse(NpdStageResolver.shouldMove(FS, UC, null));
  }

  @IsTest
  static void shouldMoveForwardIsTrue() {
    Assert.isTrue(NpdStageResolver.shouldMove(FS, UC, stages()));
  }

  @IsTest
  static void shouldMoveToTheSameStageIsFalse() {
    Assert.isFalse(NpdStageResolver.shouldMove(UC, UC, stages()));
  }

  @IsTest
  static void shouldMoveBackwardsIsFalse() {
    Assert.isFalse(
      NpdStageResolver.shouldMove(SAMPLING, UC, stages()),
      'Sampling is set by users and never moved back'
    );
  }

  @IsTest
  static void shouldMoveFromALegacyOrBlankStageIsTrue() {
    Assert.isTrue(
      NpdStageResolver.shouldMove('Initial', FS, stages()),
      'Legacy stage no longer in the map'
    );
    Assert.isTrue(NpdStageResolver.shouldMove(null, FS, stages()));
  }

  @IsTest
  static void shouldMoveToHoldOrDroppedWhenItDiffersIsTrue() {
    Assert.isTrue(
      NpdStageResolver.shouldMove(SAMPLING, HOLD, stages()),
      'Hold wins over any open stage'
    );
    Assert.isTrue(NpdStageResolver.shouldMove(HOLD, DROPPED, stages()));
    Assert.isTrue(NpdStageResolver.shouldMove(DROPPED, HOLD, stages()));
  }

  @IsTest
  static void shouldMoveToHoldOrDroppedWhenAlreadyThereIsFalse() {
    Assert.isFalse(NpdStageResolver.shouldMove(HOLD, HOLD, stages()));
    Assert.isFalse(NpdStageResolver.shouldMove(DROPPED, DROPPED, stages()));
  }

  @IsTest
  static void shouldMoveOutOfHoldOrDroppedToAnOpenStageIsTrue() {
    Assert.isTrue(NpdStageResolver.shouldMove(HOLD, FS, stages()));
    Assert.isTrue(NpdStageResolver.shouldMove(DROPPED, UC, stages()));
    Assert.isTrue(
      NpdStageResolver.shouldMove(HOLD, 'Commercial in Pipeline', stages()),
      'Not forward-only while closed'
    );
  }

  // ---------------------------------------------------------------- resolve and hasActiveRule

  @IsTest
  static void resolveReturnsTheTargetWhenItMoves() {
    Assert.areEqual(
      UC,
      NpdStageResolver.resolve(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb('Completed'),
        FS,
        stages()
      )
    );
  }

  @IsTest
  static void resolveReturnsNullWhenThereIsNoTargetOrNoMove() {
    Assert.isNull(
      NpdStageResolver.resolve(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb('Open'),
        FS,
        stages()
      ),
      'No target'
    );
    Assert.isNull(
      NpdStageResolver.resolve(
        ruleList(NpdRfqStatusTestData.ruleUnderCosting()),
        rowWithFeasb('Completed'),
        SAMPLING,
        stages()
      ),
      'Target is behind the current stage'
    );
  }

  @IsTest
  static void resolveDoesNotReopenHoldWithoutAnActiveHoldRule() {
    // Only the Feasibility Study rule is active: SAP's hold cannot be recognised, so Hold stays
    Assert.isNull(
      NpdStageResolver.resolve(
        ruleList(NpdRfqStatusTestData.ruleFeasibilityStudy()),
        sapRow('1', 'Feasibility in Progress'),
        HOLD,
        stages()
      )
    );
  }

  @IsTest
  static void resolveDoesNotReopenRfqDroppedWithoutAnActiveRfqDroppedRule() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleFeasibilityStudy(),
      NpdRfqStatusTestData.rule(
        DROPPED,
        'RFQ',
        'RFQ_STATUS',
        'RFQ Dropped',
        false
      ) // shipped inactive
    };

    Assert.isNull(
      NpdStageResolver.resolve(
        rules,
        sapRow('1', 'Feasibility in Progress'),
        DROPPED,
        stages()
      )
    );
  }

  @IsTest
  static void resolveReopensHoldWhenTheActiveHoldRuleIsNotReached() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleFeasibilityStudy(),
      NpdRfqStatusTestData.ruleHold()
    };

    Assert.areEqual(
      FS,
      NpdStageResolver.resolve(
        rules,
        sapRow('1', 'Feasibility in Progress'),
        HOLD,
        stages()
      ),
      'SAP no longer reports Hold: re-open to the reached open stage'
    );
  }

  @IsTest
  static void resolveKeepsHoldWhenTheActiveHoldRuleIsStillReached() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleFeasibilityStudy(),
      NpdRfqStatusTestData.ruleHold()
    };

    Assert.isNull(
      NpdStageResolver.resolve(rules, sapRow('1', 'Hold'), HOLD, stages()),
      'Target Hold = current stage'
    );
  }

  @IsTest
  static void resolveMovesAnOpenOpportunityToHoldWithoutNeedingAnotherRule() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.ruleFeasibilityStudy(),
      NpdRfqStatusTestData.ruleHold()
    };

    Assert.areEqual(
      HOLD,
      NpdStageResolver.resolve(rules, sapRow('1', 'Hold'), SAMPLING, stages())
    );
  }

  @IsTest
  static void hasActiveRuleIsTrueOnlyForAnActiveRuleOfThatStage() {
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>{
      NpdRfqStatusTestData.rule(HOLD, 'RFQ', 'RFQ_STATUS', 'Hold', false),
      NpdRfqStatusTestData.rule(
        ' ' + DROPPED + ' ',
        'RFQ',
        'RFQ_STATUS',
        'RFQ Dropped',
        true
      ),
      NpdRfqStatusTestData.ruleFeasibilityStudy()
    };

    Assert.isFalse(
      NpdStageResolver.hasActiveRule(rules, HOLD),
      'Inactive row does not count'
    );
    Assert.isTrue(
      NpdStageResolver.hasActiveRule(rules, DROPPED),
      'Stage__c is trimmed'
    );
    Assert.isTrue(NpdStageResolver.hasActiveRule(rules, FS));
    Assert.isFalse(
      NpdStageResolver.hasActiveRule(rules, UC),
      'No rule for the stage'
    );
  }

  @IsTest
  static void hasActiveRuleIsNullSafe() {
    Assert.isFalse(NpdStageResolver.hasActiveRule(null, HOLD));
    Assert.isFalse(
      NpdStageResolver.hasActiveRule(
        ruleList(NpdRfqStatusTestData.ruleHold()),
        null
      )
    );
    Assert.isFalse(
      NpdStageResolver.hasActiveRule(
        ruleList(NpdRfqStatusTestData.ruleHold()),
        ' '
      )
    );
    Assert.isFalse(
      NpdStageResolver.hasActiveRule(
        new List<NPD_Stage_Rule__mdt>{
          null,
          NpdRfqStatusTestData.rule(null, 'RFQ', 'RFQ_ID', '*', true)
        },
        HOLD
      )
    );
  }

  // ---------------------------------------------------------------- stage helpers

  @IsTest
  static void isSapClosedStageIsTrueOnlyForHoldAndRfqDropped() {
    Assert.isTrue(NpdStageResolver.isSapClosedStage('Hold'));
    Assert.isTrue(NpdStageResolver.isSapClosedStage('RFQ Dropped'));
    Assert.isFalse(NpdStageResolver.isSapClosedStage('Commercialized'));
    Assert.isFalse(NpdStageResolver.isSapClosedStage(FS));
    Assert.isFalse(NpdStageResolver.isSapClosedStage(null));
  }

  @IsTest
  static void stageInfoDefaultsNullFlagAndSortOrder() {
    NpdStageResolver.StageInfo info = new NpdStageResolver.StageInfo(
      'X',
      null,
      null
    );

    Assert.areEqual('X', info.apiName);
    Assert.isFalse(info.isClosed);
    Assert.areEqual(0, info.sortOrder);
  }

  @IsTest
  static void toStageInfoCopiesAQueriedOpportunityStage() {
    OpportunityStage stage = [
      SELECT ApiName, IsClosed, SortOrder
      FROM OpportunityStage
      WHERE IsActive = TRUE
      ORDER BY SortOrder
      LIMIT 1
    ];

    NpdStageResolver.StageInfo info = NpdStageResolver.toStageInfo(stage);

    Assert.areEqual(stage.ApiName, info.apiName);
    Assert.areEqual(stage.IsClosed, info.isClosed);
    Assert.areEqual(stage.SortOrder, info.sortOrder);
  }
}