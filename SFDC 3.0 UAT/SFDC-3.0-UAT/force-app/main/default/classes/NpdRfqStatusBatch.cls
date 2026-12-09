// NpdRfqStatusBatch: Daily SAP -> Salesforce sync of the RFQ status and NPD stage for open New Product
// Development Opportunities. One-way: reads from SAP (ZGBSDFM_SFDC_RFQ_STATUS via CPI); nothing is sent to SAP
// except the search keys. Run with scope 20 (see NpdRfqStatusScheduler.BATCH_SIZE): one CPI call per 20 Opportunities.
// Still bulk-safe for any scope: one callout per execute with one IT_FILTER item per Opportunity, rows matched
// back by RFQ number.
// Per Opportunity with a SAP row that carries a status (RFQ_STATUS text, e.g. "Business Awarded"):
//  - SAP_RFQ_Status__c = RFQ_STATUS text (trimmed, max 60), SAP_Status_Last_Synced__c = now, also when no stage rule matches
//  - StageName follows the active NPD_Stage_Rule__mdt rules (NpdStageResolver): RFQ-level and feasibility-level SAP
//    statuses decide the furthest stage reached; Hold / RFQ Dropped from SAP win over open stages.
//  - Forward only: the stage is never moved backwards, so stages users set manually (Sampling .. Commercialized)
//    are preserved; an Opportunity in Hold / RFQ Dropped is re-opened when SAP reports an open stage again.
//    Stage ownership is mixed: SAP drives the early stages and Hold / RFQ Dropped, users drive the later ones.
//  - SAP stage plan (STAGES): TAT_Tracker__c gets one row per Opportunity and SAP stage, updated on every run
//    (NpdSapStageService); the 'SAP Stage' rules move StageName to the last completed SAP stage. TAT failures are
//    logged and never block the Opportunity update.
// Rows without an RFQ status (no RFQ row / message-only row) are counted (noSapRow) and left untouched.
// Runs without sharing: a system job that must reach every open NPD Opportunity regardless of who scheduled it.
// Every update also sets SAP_Status_Last_Synced__c, which exempts it from NPD_Stage_Locked_To_SAP (stage from SAP).
public without sharing class NpdRfqStatusBatch implements Database.Batchable<SObject>, Database.AllowsCallouts, Database.Stateful {
  @TestVisible
  private static final String NPD_RECORD_TYPE = 'New_Product_Development';
  @TestVisible
  private static final String STAGE_HOLD = NpdStageResolver.STAGE_HOLD;
  @TestVisible
  private static final String STAGE_RFQ_DROPPED = NpdStageResolver.STAGE_RFQ_DROPPED;
  // Closed stages SAP can still move an Opportunity out of (an RFQ taken off hold or re-opened in SAP)
  @TestVisible
  private static final Set<String> SAP_REOPENABLE_STAGES = new Set<String>{
    STAGE_HOLD,
    STAGE_RFQ_DROPPED
  };
  // SAP_RFQ_Status__c is Text(60)
  private static final Integer STATUS_MAX_LENGTH = 60;
  private static final Integer MAX_LOGGED_FAILURES = 50;

  // Tests: when not null, replaces the active NPD_Stage_Rule__mdt records (CMDT cannot be inserted in tests)
  @TestVisible
  private static List<NPD_Stage_Rule__mdt> rulesOverride;
  // Tests: when not null, replaces the active OpportunityStage lookup (ApiName -> stage info)
  @TestVisible
  private static Map<String, NpdStageResolver.StageInfo> stagesOverride;
  // Active stages, read once per transaction
  private static Map<String, NpdStageResolver.StageInfo> activeStagesCache;

  // Stateful counters, summarised in finish()
  public Integer processed = 0;
  public Integer updated = 0;
  public Integer stageChanged = 0;
  public Integer noRuleMatch = 0;
  public Integer noSapRow = 0;
  public Integer rfqMismatch = 0;
  public Integer calloutFailures = 0;
  public Integer updateFailures = 0;
  public Integer tatWritten = 0;
  public Integer tatFailures = 0;

  // System lookup of every open NPD Opportunity (plus those in Hold / RFQ Dropped, which SAP can re-open) that has
  // an RFQ number: system mode so the result does not depend on the scheduling user's field access.
  public Database.QueryLocator start(Database.BatchableContext bc) {
    return Database.getQueryLocator(
      [
        SELECT
          Id,
          Opportunity_Id__c,
          SAP_RFQ_Number__c,
          Sales_Org__c,
          Division__c,
          StageName,
          SAP_RFQ_Status__c
        FROM Opportunity
        WHERE
          RecordType.DeveloperName = :NPD_RECORD_TYPE
          AND (IsClosed = FALSE
          OR StageName IN :SAP_REOPENABLE_STAGES)
          AND SAP_RFQ_Number__c != NULL
        WITH SYSTEM_MODE
        ORDER BY Id
      ]
    );
  }

  public void execute(Database.BatchableContext bc, List<Opportunity> scope) {
    List<Opportunity> opps = new List<Opportunity>();
    List<NpdRfqStatusWrapper.FilterItem> filters = new List<NpdRfqStatusWrapper.FilterItem>();
    for (Opportunity opp : scope) {
      if (String.isNotBlank(opp.SAP_RFQ_Number__c)) {
        opps.add(opp);
        filters.add(NpdRfqStatusService.buildFilter(opp));
      }
    }
    if (opps.isEmpty()) {
      return;
    }
    processed += opps.size();

    // Callout first, DML afterwards. The service already wrote Error_Log__c for HTTP / token / parse failures.
    apply(opps, NpdRfqStatusService.fetchStatus(filters));
  }

  // Applies a SAP RFQ status result to the given Opportunities: SAP_RFQ_Status__c, sync time, StageName (rules)
  // and the TAT rows of the SAP stage plan. No callout: also used by the LWC Refresh (NpdRfqStatusController.syncFromSap)
  // with the result it already fetched. Opportunities need Id, Opportunity_Id__c, SAP_RFQ_Number__c and StageName.
  public void apply(
    List<Opportunity> opps,
    NpdRfqStatusWrapper.Result result
  ) {
    if (result.statusCode != 200) {
      calloutFailures += opps.size();
      return;
    }
    if ('E'.equals(result.returnType)) {
      calloutFailures += opps.size();
      logProblem(
        'execute',
        'SAP returned an error for RFQ ' +
          firstRfq(opps) +
          ': ' +
          result.returnMessage,
        opps[0].Id
      );
      return;
    }

    List<NPD_Stage_Rule__mdt> rules = activeRules();
    Map<String, NpdStageResolver.StageInfo> stages = activeStages();
    Datetime syncedAt = Datetime.now();
    List<Opportunity> toUpdate = new List<Opportunity>();
    List<Boolean> stageChangedFlags = new List<Boolean>();
    List<Error_Log__c> failures = new List<Error_Log__c>();
    Map<Id, NpdRfqStatusWrapper.RfqStatus> stageRowsByOppId = new Map<Id, NpdRfqStatusWrapper.RfqStatus>();

    for (Opportunity opp : opps) {
      NpdRfqStatusWrapper.RfqStatus row = NpdRfqStatusService.findRow(
        result,
        opp.SAP_RFQ_Number__c
      );
      String text = row == null ? null : statusText(row);
      if (text == null) {
        // No RFQ row, or a row that only carries a message (e.g. "RFQ details not found in SAP")
        noSapRow++;
        continue;
      }

      if (!NpdRfqStatusService.belongsToOpportunity(row, opp)) {
        // SAP row belongs to another opportunity: no update, one log line (no SAP data)
        rfqMismatch++;
        if (failures.size() < MAX_LOGGED_FAILURES) {
          failures.add(
            ExceptionLogger.logError(
              'NpdRfqStatusBatch',
              'execute',
              'RfqMismatch',
              String.valueOf(opp.Id),
              'SAP RFQ ' +
                opp.SAP_RFQ_Number__c +
                ' belongs to another opportunity in SAP; Opportunity ' +
                opp.Id +
                ' not updated.',
              true
            )
          );
        }
        continue;
      }

      if (!NpdSapStageService.stagesOf(row).isEmpty()) {
        stageRowsByOppId.put(opp.Id, row);
      }

      Opportunity change = new Opportunity(
        Id = opp.Id,
        SAP_RFQ_Status__c = text,
        SAP_Status_Last_Synced__c = syncedAt
      );

      Boolean stageMoves = false;
      String target = NpdStageResolver.targetStage(rules, row, stages);
      if (target == null) {
        noRuleMatch++; // status and sync time are still stored
      } else {
        // resolve() applies forward-only and the Hold / RFQ Dropped re-open guard
        String newStage = NpdStageResolver.resolve(
          rules,
          row,
          opp.StageName,
          stages
        );
        if (newStage != null) {
          change.StageName = newStage;
          stageMoves = true;
        }
      }
      toUpdate.add(change);
      stageChangedFlags.add(stageMoves);
    }

    List<Database.SaveResult> saveResults = toUpdate.isEmpty()
      ? new List<Database.SaveResult>()
      : Database.update(toUpdate, false, AccessLevel.SYSTEM_MODE);
    for (Integer i = 0; i < saveResults.size(); i++) {
      if (saveResults[i].isSuccess()) {
        updated++;
        if (stageChangedFlags[i]) {
          stageChanged++;
        }
      } else {
        updateFailures++;
        if (failures.size() < MAX_LOGGED_FAILURES) {
          failures.add(
            ExceptionLogger.logError(
              'NpdRfqStatusBatch',
              'execute',
              'DmlException',
              String.valueOf(toUpdate[i].Id),
              saveResults[i].getErrors()[0].getMessage(),
              true
            )
          );
        }
      }
    }
    writeTatRows(stageRowsByOppId, failures);
    if (!failures.isEmpty()) {
      try {
        ExceptionLogger.logErrorList(failures);
      } catch (Exception logEx) {
        System.debug(
          LoggingLevel.WARN,
          'NpdRfqStatusBatch: could not write Error_Log__c: ' +
          logEx.getMessage()
        );
      }
    }
  }

  public void finish(Database.BatchableContext bc) {
    String summary =
      'NpdRfqStatusBatch finished: processed=' +
      processed +
      ', updated=' +
      updated +
      ', stageChanged=' +
      stageChanged +
      ', noRuleMatch=' +
      noRuleMatch +
      ', noSapRow=' +
      noSapRow +
      ', rfqMismatch=' +
      rfqMismatch +
      ', calloutFailures=' +
      calloutFailures +
      ', updateFailures=' +
      updateFailures +
      ', tatWritten=' +
      tatWritten +
      ', tatFailures=' +
      tatFailures;
    System.debug(summary);
    if (calloutFailures > 0 || updateFailures > 0 || tatFailures > 0) {
      logProblem('finish', summary, null);
    }
  }

  // Inserts / updates the TAT_Tracker__c rows of the SAP stage plan (partial success). Never throws: failures are
  // counted and added to the error log list.
  private void writeTatRows(
    Map<Id, NpdRfqStatusWrapper.RfqStatus> stageRowsByOppId,
    List<Error_Log__c> failures
  ) {
    if (stageRowsByOppId.isEmpty()) {
      return;
    }
    try {
      List<TAT_Tracker__c> tatRows = NpdSapStageService.buildTatRows(
        stageRowsByOppId
      );
      if (tatRows.isEmpty()) {
        return;
      }
      List<Database.UpsertResult> results = Database.upsert(
        tatRows,
        false,
        AccessLevel.SYSTEM_MODE
      );
      for (Integer i = 0; i < results.size(); i++) {
        if (results[i].isSuccess()) {
          tatWritten++;
        } else {
          tatFailures++;
          if (failures.size() < MAX_LOGGED_FAILURES) {
            failures.add(
              ExceptionLogger.logError(
                'NpdRfqStatusBatch',
                'writeTatRows',
                'DmlException',
                String.valueOf(
                  tatRows[i].Opportunity__c != null
                    ? tatRows[i].Opportunity__c
                    : tatRows[i].Id
                ),
                results[i].getErrors()[0].getMessage(),
                true
              )
            );
          }
        }
      }
    } catch (Exception e) {
      tatFailures += stageRowsByOppId.size();
      if (failures.size() < MAX_LOGGED_FAILURES) {
        failures.add(
          ExceptionLogger.logError(
            'NpdRfqStatusBatch',
            'writeTatRows',
            e.getTypeName(),
            null,
            e.getMessage(),
            true
          )
        );
      }
    }
  }

  // Active NPD_Stage_Rule__mdt rows (no SOQL: getAll()); the resolver ignores inactive rows too
  @TestVisible
  private static List<NPD_Stage_Rule__mdt> activeRules() {
    if (rulesOverride != null) {
      return rulesOverride;
    }
    List<NPD_Stage_Rule__mdt> rules = new List<NPD_Stage_Rule__mdt>();
    for (NPD_Stage_Rule__mdt rule : NPD_Stage_Rule__mdt.getAll().values()) {
      if (rule.Active__c == true) {
        rules.add(rule);
      }
    }
    return rules;
  }

  // Active OpportunityStage records by API name: one system-mode query per transaction
  @TestVisible
  private static Map<String, NpdStageResolver.StageInfo> activeStages() {
    if (stagesOverride != null) {
      return stagesOverride;
    }
    if (activeStagesCache == null) {
      activeStagesCache = new Map<String, NpdStageResolver.StageInfo>();
      for (OpportunityStage stage : [
        SELECT ApiName, IsClosed, SortOrder
        FROM OpportunityStage
        WHERE IsActive = TRUE
        WITH SYSTEM_MODE
      ]) {
        activeStagesCache.put(
          stage.ApiName,
          NpdStageResolver.toStageInfo(stage)
        );
      }
    }
    return activeStagesCache;
  }

  // Status text to store: RFQ_STATUS trimmed, max 60; null when the row has no status
  private static String statusText(NpdRfqStatusWrapper.RfqStatus row) {
    return String.isBlank(row.RFQ_STATUS)
      ? null
      : row.RFQ_STATUS.trim().left(STATUS_MAX_LENGTH);
  }

  private static String firstRfq(List<Opportunity> opps) {
    return opps[0].SAP_RFQ_Number__c;
  }

  private static void logProblem(
    String methodName,
    String message,
    Id relatedId
  ) {
    try {
      ExceptionLogger.logError(
        'NpdRfqStatusBatch',
        methodName,
        null,
        relatedId == null ? null : String.valueOf(relatedId),
        message,
        false
      );
    } catch (Exception logEx) {
      System.debug(
        LoggingLevel.WARN,
        'NpdRfqStatusBatch: could not write Error_Log__c: ' + logEx.getMessage()
      );
    }
  }
}