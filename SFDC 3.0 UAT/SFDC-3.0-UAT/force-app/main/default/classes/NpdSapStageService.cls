// NpdSapStageService: SAP NPD stage plan (STAGES table of the RFQ status reply) -> effective stage status and
// TAT_Tracker__c rows. No callouts, no DML. Used by:
//  - NpdRfqStatusService: fills Stage.EFFECTIVE_STATUS after parsing (LWC display and batch)
//  - NpdStageResolver: rule level 'SAP Stage' (Opportunity stage from the last completed SAP stage)
//  - NpdRfqStatusBatch: TAT_Tracker__c rows, one per Opportunity and SAP stage, updated on every run
//
// Effective status, per feasibility (FEASB):
//  - Completed: SAP says COMPLETED, or a later stage (higher STAGE_SEQ) of the same feasibility is COMPLETED
//    (SAP leaves earlier stages IN PROGRESS when it closes a later one)
//  - In Progress: not completed and an actual start date is set
//  - Not Started: not completed and no actual start date
public with sharing class NpdSapStageService {
  public static final String COMPLETED = 'Completed';
  public static final String IN_PROGRESS = 'In Progress';
  public static final String NOT_STARTED = 'Not Started';
  private static final String SAP_COMPLETED = 'COMPLETED';
  private static final Set<String> BLANK_DATES = new Set<String>{
    '',
    '0000-00-00',
    '00000000'
  };

  public static void applyEffectiveStatus(
    List<NpdRfqStatusWrapper.RfqStatus> rows
  ) {
    if (rows == null) {
      return;
    }
    for (NpdRfqStatusWrapper.RfqStatus row : rows) {
      applyEffectiveStatus(row);
    }
  }

  // Sets EFFECTIVE_STATUS on every stage of the row (see header). Idempotent.
  public static void applyEffectiveStatus(NpdRfqStatusWrapper.RfqStatus row) {
    List<NpdRfqStatusWrapper.Stage> stages = stagesOf(row);
    Map<String, Integer> lastCompletedSeq = new Map<String, Integer>();
    for (NpdRfqStatusWrapper.Stage s : stages) {
      Integer seq = seqOf(s);
      if (isSapCompleted(s) && seq != null) {
        String key = feasKey(s);
        if (!lastCompletedSeq.containsKey(key) || seq > lastCompletedSeq.get(key)) {
          lastCompletedSeq.put(key, seq);
        }
      }
    }
    for (NpdRfqStatusWrapper.Stage s : stages) {
      Integer seq = seqOf(s);
      Integer last = lastCompletedSeq.get(feasKey(s));
      if (isSapCompleted(s) || (seq != null && last != null && seq <= last)) {
        s.EFFECTIVE_STATUS = COMPLETED;
      } else if (toDate(s.ACT_START) != null) {
        s.EFFECTIVE_STATUS = IN_PROGRESS;
      } else {
        s.EFFECTIVE_STATUS = NOT_STARTED;
      }
    }
  }

  // Upper-case names of the stages that are effectively completed (any feasibility)
  public static Set<String> completedStageNames(
    NpdRfqStatusWrapper.RfqStatus row
  ) {
    applyEffectiveStatus(row);
    Set<String> names = new Set<String>();
    for (NpdRfqStatusWrapper.Stage s : stagesOf(row)) {
      if (COMPLETED.equals(s.EFFECTIVE_STATUS) && String.isNotBlank(s.STAGE_NAME)) {
        names.add(s.STAGE_NAME.trim().toUpperCase());
      }
    }
    return names;
  }

  // Stage rows of the RFQ row (never null, null rows skipped)
  public static List<NpdRfqStatusWrapper.Stage> stagesOf(
    NpdRfqStatusWrapper.RfqStatus row
  ) {
    List<NpdRfqStatusWrapper.Stage> stages = new List<NpdRfqStatusWrapper.Stage>();
    if (row != null && row.STAGES != null && row.STAGES.item != null) {
      for (NpdRfqStatusWrapper.Stage s : row.STAGES.item) {
        if (s != null) {
          stages.add(s);
        }
      }
    }
    return stages;
  }

  // TAT_Tracker__c rows to upsert (record type Opportunity_TAT): one row per Opportunity and SAP stage name
  // (Stage__c = STAGE_NAME), with Status__c = effective status, Entry_Time__c / Exit_Time__c = actual start / end
  // (midnight), Planned_Start/End_Date__c and Actual_Start/End_Date__c = the SAP dates. Existing rows are matched
  // on Opportunity + Stage__c and only returned (with their Id) when something changed; Previous_Status__c keeps the
  // status before the change. When several feasibilities carry the same stage, the most advanced one is used.
  // One SOQL query, only when there is at least one stage.
  public static List<TAT_Tracker__c> buildTatRows(
    Map<Id, NpdRfqStatusWrapper.RfqStatus> rowsByOppId
  ) {
    List<TAT_Tracker__c> result = new List<TAT_Tracker__c>();
    if (rowsByOppId == null || rowsByOppId.isEmpty()) {
      return result;
    }
    // Opportunity Id -> upper-case stage name -> chosen stage row
    Map<Id, Map<String, NpdRfqStatusWrapper.Stage>> chosen = new Map<Id, Map<String, NpdRfqStatusWrapper.Stage>>();
    Set<String> names = new Set<String>();
    for (Id oppId : rowsByOppId.keySet()) {
      NpdRfqStatusWrapper.RfqStatus row = rowsByOppId.get(oppId);
      applyEffectiveStatus(row);
      Map<String, NpdRfqStatusWrapper.Stage> byName = new Map<String, NpdRfqStatusWrapper.Stage>();
      for (NpdRfqStatusWrapper.Stage s : stagesOf(row)) {
        if (String.isBlank(s.STAGE_NAME)) {
          continue;
        }
        String key = s.STAGE_NAME.trim().toUpperCase();
        NpdRfqStatusWrapper.Stage current = byName.get(key);
        if (current == null || rank(s) > rank(current)) {
          byName.put(key, s);
        }
        names.add(s.STAGE_NAME.trim());
      }
      if (!byName.isEmpty()) {
        chosen.put(oppId, byName);
      }
    }
    if (chosen.isEmpty()) {
      return result;
    }

    Set<Id> oppIds = chosen.keySet();
    Id recordTypeId = opportunityTatRecordTypeId();
    Map<String, TAT_Tracker__c> existing = new Map<String, TAT_Tracker__c>();
    for (TAT_Tracker__c tat : [
      SELECT
        Id,
        Opportunity__c,
        Stage__c,
        Status__c,
        Entry_Time__c,
        Exit_Time__c,
        Planned_Start_Date__c,
        Planned_End_Date__c,
        Actual_Start_Date__c,
        Actual_End_Date__c,
        RecordTypeId
      FROM TAT_Tracker__c
      WHERE Opportunity__c IN :oppIds AND Stage__c IN :names
      WITH SYSTEM_MODE
      ORDER BY CreatedDate, Id
    ]) {
      String key = tat.Opportunity__c + '|' + tat.Stage__c.trim().toUpperCase();
      if (!existing.containsKey(key)) {
        existing.put(key, tat); // oldest row wins if duplicates exist
      }
    }

    for (Id oppId : chosen.keySet()) {
      Map<String, NpdRfqStatusWrapper.Stage> byName = chosen.get(oppId);
      for (String key : byName.keySet()) {
        NpdRfqStatusWrapper.Stage s = byName.get(key);
        TAT_Tracker__c target = new TAT_Tracker__c(
          Status__c = s.EFFECTIVE_STATUS,
          Entry_Time__c = toDatetime(s.ACT_START),
          Exit_Time__c = toDatetime(s.ACT_END),
          Planned_Start_Date__c = toDate(s.PLAN_START),
          Planned_End_Date__c = toDate(s.PLAN_END),
          Actual_Start_Date__c = toDate(s.ACT_START),
          Actual_End_Date__c = toDate(s.ACT_END)
        );
        if (recordTypeId != null) {
          target.RecordTypeId = recordTypeId;
        }
        TAT_Tracker__c old = existing.get(oppId + '|' + key);
        if (old == null) {
          target.Opportunity__c = oppId;
          target.Stage__c = s.STAGE_NAME.trim();
          result.add(target);
        } else if (isChanged(old, target)) {
          target.Id = old.Id;
          if (old.Status__c != target.Status__c) {
            target.Previous_Status__c = old.Status__c;
          }
          result.add(target);
        }
      }
    }
    return result;
  }

  // True when a TAT field the batch owns differs between the stored row and the SAP values
  private static Boolean isChanged(TAT_Tracker__c old, TAT_Tracker__c target) {
    for (
      Schema.SObjectField field : new List<Schema.SObjectField>{
        TAT_Tracker__c.Status__c,
        TAT_Tracker__c.Entry_Time__c,
        TAT_Tracker__c.Exit_Time__c,
        TAT_Tracker__c.Planned_Start_Date__c,
        TAT_Tracker__c.Planned_End_Date__c,
        TAT_Tracker__c.Actual_Start_Date__c,
        TAT_Tracker__c.Actual_End_Date__c
      }
    ) {
      if (old.get(field) != target.get(field)) {
        return true;
      }
    }
    return target.RecordTypeId != null && old.RecordTypeId != target.RecordTypeId;
  }

  // Record type of the Opportunity TAT rows (the Lead TAT rows use Lead_TAT); null when it does not exist
  private static Id opportunityTatRecordTypeId() {
    Schema.RecordTypeInfo info = Schema.SObjectType.TAT_Tracker__c.getRecordTypeInfosByDeveloperName()
      .get('Opportunity_TAT');
    return info == null ? null : info.getRecordTypeId();
  }

  // 'YYYY-MM-DD' or 'YYYYMMDD' -> Date; blank / '0000-00-00' / unreadable -> null
  @TestVisible
  private static Date toDate(String value) {
    String v = value == null ? '' : value.trim();
    if (BLANK_DATES.contains(v)) {
      return null;
    }
    String digits = v.replace('-', '');
    if (digits.length() != 8 || !digits.isNumeric()) {
      return null;
    }
    try {
      Date d = Date.newInstance(
        Integer.valueOf(digits.left(4)),
        Integer.valueOf(digits.mid(4, 2)),
        Integer.valueOf(digits.right(2))
      );
      // Date.newInstance rolls invalid days over (e.g. 2026-02-31): reject those
      return d.month() == Integer.valueOf(digits.mid(4, 2)) ? d : null;
    } catch (Exception e) {
      return null;
    }
  }

  // Midnight of the SAP date in the running user's time zone, or null
  private static Datetime toDatetime(String value) {
    Date d = toDate(value);
    return d == null ? null : Datetime.newInstance(d, Time.newInstance(0, 0, 0, 0));
  }

  private static Boolean isSapCompleted(NpdRfqStatusWrapper.Stage s) {
    return s.STATUS != null && SAP_COMPLETED.equalsIgnoreCase(s.STATUS.trim());
  }

  private static Integer seqOf(NpdRfqStatusWrapper.Stage s) {
    String v = s.STAGE_SEQ == null ? '' : s.STAGE_SEQ.trim();
    return v.isNumeric() ? Integer.valueOf(v) : null;
  }

  private static String feasKey(NpdRfqStatusWrapper.Stage s) {
    return s.FEASB == null ? '' : s.FEASB.trim().toUpperCase();
  }

  private static Integer rank(NpdRfqStatusWrapper.Stage s) {
    if (COMPLETED.equals(s.EFFECTIVE_STATUS)) {
      return 3;
    }
    return IN_PROGRESS.equals(s.EFFECTIVE_STATUS) ? 2 : 1;
  }
}