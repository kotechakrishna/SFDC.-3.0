// NpdStageResolver: Pure logic that turns a SAP RFQ status row into an NPD Opportunity stage using the
// NPD_Stage_Rule__mdt rules. No SOQL, no DML: the caller passes the rules, the SAP row and the active stages.
// Used by NpdRfqStatusBatch (daily SAP -> Salesforce stage sync).
//
// Rule semantics:
//  - Only Active__c rows count. A row applies unless Applies_When_Field__c is set and the RFQ-level value of that
//    field is not in Applies_When_Values__c.
//  - Level RFQ: satisfied when the RFQ-level value of SAP_Field__c matches SAP_Values__c.
//  - Level Feasibility: only feasibilities with a non-blank value for SAP_Field__c are considered; satisfied when
//    there is at least one and ALL of them match (the slowest feasibility decides). No such feasibility -> the row is
//    not applicable (ignored).
//  - Level SAP Stage: SAP_Values__c lists SAP stage names (STAGES.STAGE_NAME); satisfied when at least one of them is
//    effectively completed (NpdSapStageService: a stage before a COMPLETED stage counts as completed). No STAGES
//    in the reply -> the row is not applicable (ignored). SAP_Field__c must be filled (use STAGE_NAME).
//  - SAP_Values__c: ';' separated list, trimmed, case-insensitive; '*' = any non-blank value.
//  - A stage is reached when it has at least one applicable row and all its applicable rows are satisfied.
//  - Target: RFQ Dropped (wins) or Hold when reached, otherwise the furthest reached open stage by
//    OpportunityStage.SortOrder. Rule stages that are not active OpportunityStages are ignored, and no closed stage
//    other than Hold / RFQ Dropped is ever a target (Commercialized / Closed Won are never set from SAP).
//  - Forward only (see shouldMove): manual stages after the SAP-driven ones are never moved backwards.
public with sharing class NpdStageResolver {
  public static final String STAGE_HOLD = 'Hold';
  public static final String STAGE_RFQ_DROPPED = 'RFQ Dropped';
  public static final String LEVEL_RFQ = 'RFQ';
  public static final String LEVEL_FEASIBILITY = 'Feasibility';
  public static final String LEVEL_SAP_STAGE = 'SAP Stage';
  public static final String ANY_VALUE = '*';

  // Active OpportunityStage as the resolver needs it (OpportunityStage records cannot be built in tests)
  public class StageInfo {
    public String apiName;
    public Boolean isClosed;
    public Integer sortOrder;

    public StageInfo(String apiName, Boolean isClosed, Integer sortOrder) {
      this.apiName = apiName;
      this.isClosed = isClosed == true;
      this.sortOrder = sortOrder == null ? 0 : sortOrder;
    }
  }

  public static StageInfo toStageInfo(OpportunityStage stage) {
    return new StageInfo(stage.ApiName, stage.IsClosed, stage.SortOrder);
  }

  // Stage to set on the Opportunity, or null for "no change". Combines targetStage and shouldMove.
  // An Opportunity in Hold / RFQ Dropped is only re-opened when an active rule for that stage exists: otherwise
  // SAP's hold / drop cannot be recognised (e.g. the rule is still switched off) and re-opening would be a guess.
  public static String resolve(
    List<NPD_Stage_Rule__mdt> rules,
    NpdRfqStatusWrapper.RfqStatus row,
    String currentStage,
    Map<String, StageInfo> stagesByApiName
  ) {
    String target = targetStage(rules, row, stagesByApiName);
    if (
      isSapClosedStage(currentStage) &&
      !isSapClosedStage(target) &&
      !hasActiveRule(rules, currentStage)
    ) {
      return null;
    }
    return shouldMove(currentStage, target, stagesByApiName) ? target : null;
  }

  // True when at least one active rule targets the stage
  public static Boolean hasActiveRule(
    List<NPD_Stage_Rule__mdt> rules,
    String stage
  ) {
    if (rules == null || String.isBlank(stage)) {
      return false;
    }
    for (NPD_Stage_Rule__mdt rule : rules) {
      if (
        rule != null &&
        rule.Active__c == true &&
        rule.Stage__c != null &&
        stage.equals(rule.Stage__c.trim())
      ) {
        return true;
      }
    }
    return false;
  }

  // Stage SAP says the RFQ has reached (RFQ Dropped / Hold / furthest open stage), or null when no rule stage is reached.
  public static String targetStage(
    List<NPD_Stage_Rule__mdt> rules,
    NpdRfqStatusWrapper.RfqStatus row,
    Map<String, StageInfo> stagesByApiName
  ) {
    if (rules == null || row == null || stagesByApiName == null) {
      return null;
    }
    // Per stage: number of applicable rules and number of those that are not satisfied
    Map<String, Integer> applicableByStage = new Map<String, Integer>();
    Map<String, Integer> unsatisfiedByStage = new Map<String, Integer>();
    for (NPD_Stage_Rule__mdt rule : rules) {
      if (
        rule == null ||
        rule.Active__c != true ||
        String.isBlank(rule.Stage__c)
      ) {
        continue;
      }
      String stage = rule.Stage__c.trim();
      StageInfo info = stagesByApiName.get(stage);
      if (info == null || (info.isClosed && !isSapClosedStage(stage))) {
        continue; // not an active stage, or a closed stage SAP never sets
      }
      Boolean satisfied = evaluate(rule, row);
      if (satisfied == null) {
        continue; // rule does not apply to this RFQ
      }
      applicableByStage.put(
        stage,
        (applicableByStage.containsKey(stage)
          ? applicableByStage.get(stage)
          : 0) + 1
      );
      if (!satisfied) {
        unsatisfiedByStage.put(
          stage,
          (unsatisfiedByStage.containsKey(stage)
            ? unsatisfiedByStage.get(stage)
            : 0) + 1
        );
      }
    }

    String furthest = null;
    Boolean dropped = false;
    Boolean hold = false;
    for (String stage : applicableByStage.keySet()) {
      if (unsatisfiedByStage.containsKey(stage)) {
        continue; // at least one applicable rule is not satisfied
      }
      if (STAGE_RFQ_DROPPED.equals(stage)) {
        dropped = true;
      } else if (STAGE_HOLD.equals(stage)) {
        hold = true;
      } else if (
        furthest == null ||
        isFurther(stagesByApiName.get(stage), stagesByApiName.get(furthest))
      ) {
        furthest = stage;
      }
    }
    if (dropped) {
      return STAGE_RFQ_DROPPED;
    }
    return hold ? STAGE_HOLD : furthest;
  }

  // Forward-only rule: true when the Opportunity must be moved from currentStage to target.
  //  - target Hold / RFQ Dropped: move when it differs from the current stage
  //  - current Hold / RFQ Dropped and target an open stage: SAP re-opened the RFQ, move
  //  - otherwise move only when the target comes after the current stage by SortOrder
  //    (current stage unknown / legacy = 0)
  public static Boolean shouldMove(
    String currentStage,
    String target,
    Map<String, StageInfo> stagesByApiName
  ) {
    if (
      String.isBlank(target) ||
      stagesByApiName == null ||
      !stagesByApiName.containsKey(target)
    ) {
      return false;
    }
    if (isSapClosedStage(target)) {
      return !target.equals(currentStage);
    }
    if (isSapClosedStage(currentStage)) {
      return true;
    }
    StageInfo current = currentStage == null
      ? null
      : stagesByApiName.get(currentStage);
    Integer currentOrder = current == null ? 0 : current.sortOrder;
    return stagesByApiName.get(target).sortOrder > currentOrder;
  }

  // True for the closed stages that SAP owns (RFQ Dropped, Hold)
  public static Boolean isSapClosedStage(String stage) {
    return STAGE_HOLD.equals(stage) || STAGE_RFQ_DROPPED.equals(stage);
  }

  // true = rule applies and is satisfied, false = applies and is not satisfied, null = does not apply
  private static Boolean evaluate(
    NPD_Stage_Rule__mdt rule,
    NpdRfqStatusWrapper.RfqStatus row
  ) {
    if (
      String.isNotBlank(rule.Applies_When_Field__c) &&
      !matches(
        row.getValue(rule.Applies_When_Field__c.trim()),
        rule.Applies_When_Values__c
      )
    ) {
      return null;
    }
    if (String.isBlank(rule.SAP_Field__c)) {
      return null;
    }
    String field = rule.SAP_Field__c.trim();
    if (LEVEL_RFQ.equalsIgnoreCase(rule.Level__c)) {
      return matches(row.getValue(field), rule.SAP_Values__c);
    }
    if (LEVEL_FEASIBILITY.equalsIgnoreCase(rule.Level__c)) {
      Integer considered = 0;
      if (row.FEASIBILITY != null && row.FEASIBILITY.item != null) {
        for (
          NpdRfqStatusWrapper.Feasibility feasibility : row.FEASIBILITY.item
        ) {
          String value = feasibility == null
            ? null
            : feasibility.getValue(field);
          if (String.isBlank(value)) {
            continue;
          }
          considered++;
          if (!matches(value, rule.SAP_Values__c)) {
            return false;
          }
        }
      }
      return considered == 0 ? null : true;
    }
    if (LEVEL_SAP_STAGE.equalsIgnoreCase(rule.Level__c)) {
      if (NpdSapStageService.stagesOf(row).isEmpty()) {
        return null;
      }
      Set<String> completed = NpdSapStageService.completedStageNames(row);
      for (String name : completed) {
        if (matches(name, rule.SAP_Values__c)) {
          return true;
        }
      }
      return false;
    }
    return null; // unknown level
  }

  // Value (trimmed, case-insensitive) is in the ';' separated list; '*' matches any non-blank value
  private static Boolean matches(String value, String allowedValues) {
    if (String.isBlank(value) || String.isBlank(allowedValues)) {
      return false;
    }
    String actual = value.trim();
    for (String allowed : allowedValues.split(';')) {
      String candidate = allowed.trim();
      if (
        candidate.equals(ANY_VALUE) ||
        (String.isNotBlank(candidate) && candidate.equalsIgnoreCase(actual))
      ) {
        return true;
      }
    }
    return false;
  }

  // a comes after b by SortOrder (ties: alphabetical, so the result does not depend on set ordering)
  private static Boolean isFurther(StageInfo a, StageInfo b) {
    return a.sortOrder > b.sortOrder ||
      (a.sortOrder == b.sortOrder &&
      a.apiName < b.apiName);
  }
}