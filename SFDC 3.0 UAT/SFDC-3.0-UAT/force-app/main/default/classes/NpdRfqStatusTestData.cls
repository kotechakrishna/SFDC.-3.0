// NpdRfqStatusTestData: test-only helpers shared by the NpdRfqStatus*Test / NpdStageResolverTest classes (callout mock,
// SAP response builders, stage rules, users, Account / NPD Opportunity builders). Not part of the production code.
@IsTest
public class NpdRfqStatusTestData {
  public static final String SALES_ORG = '1100';
  public static final String DIVISION = '00';
  public static final String RFQ_BASE = '2025030'; // + 3 digits = 10-character RFQ number
  public static final String PROFILE_ADMIN = 'System Administrator';
  public static final String PROFILE_NO_ACCESS = 'Minimum Access - Salesforce';
  public static final String PROFILE_STANDARD = 'Standard User';
  public static final String PROFILE_API_ONLY = 'Minimum Access - API Only Integrations';

  public static final String STAGE_FEASIBILITY_STUDY = 'Feasibility Study';
  public static final String STAGE_UNDER_COSTING = 'Under Costing';
  public static final String STAGE_PRICE_NEGOTIATION = 'Price Negotiation';
  public static final String STAGE_SAMPLING = 'Sampling';
  public static final String STAGE_RESAMPLING = 'Re-sampling';
  public static final String STAGE_HOLD = 'Hold';
  public static final String STAGE_RFQ_DROPPED = 'RFQ Dropped';

  // ---------------------------------------------------------------- callout mock

  // Router for the SAP token call and the RFQ status call. Records what the status call sent.
  public class RfqMock implements HttpCalloutMock {
    public Integer tokenStatus = 200;
    public String tokenBody = '{"access_token":"test_access_token"}';
    public Integer apiStatus = 200;
    public String apiBody = '';
    public Boolean throwOnApi = false;

    public Integer tokenCalls = 0;
    public Integer apiCalls = 0;
    public String lastEndpoint;
    public String lastBody;
    public String lastAuthorization;
    public String lastContentType;

    public RfqMock() {
    }

    public RfqMock(Integer apiStatus, String apiBody) {
      this.apiStatus = apiStatus;
      this.apiBody = apiBody;
    }

    public HttpResponse respond(HttpRequest req) {
      HttpResponse response = new HttpResponse();
      if (req.getEndpoint().contains('Token')) {
        tokenCalls++;
        response.setStatusCode(tokenStatus);
        response.setBody(tokenBody);
        return response;
      }
      apiCalls++;
      lastEndpoint = req.getEndpoint();
      lastBody = req.getBody();
      lastAuthorization = req.getHeader('Authorization');
      lastContentType = req.getHeader('Content-Type');
      if (throwOnApi) {
        throw new CalloutException('Read timed out');
      }
      response.setStatusCode(apiStatus);
      response.setBody(apiBody);
      return response;
    }
  }

  // ---------------------------------------------------------------- SAP response builders

  // One ET_RFQ_STATUS row. rfqStatus is the SAP status TEXT (e.g. 'Feasibility in Progress'): there are no *_TXT fields.
  // Null arguments are left out of the row.
  public static Map<String, Object> row(
    String rfqId,
    String rfqStatus,
    String oppCode
  ) {
    Map<String, Object> r = new Map<String, Object>();
    if (rfqId != null) {
      r.put('RFQ_ID', rfqId);
    }
    if (rfqStatus != null) {
      r.put('RFQ_STATUS', rfqStatus);
    }
    if (oppCode != null) {
      r.put('OPP_CODE', oppCode);
    }
    return r;
  }

  // Adds FEASIBILITY {"item": [...]} to a row; each feasibility is a map of SAP field -> text (e.g. FEASB_STATUS)
  public static Map<String, Object> withFeasibilities(
    Map<String, Object> row,
    List<Map<String, Object>> feasibilities
  ) {
    row.put('FEASIBILITY', new Map<String, Object>{ 'item' => feasibilities });
    return row;
  }

  // Standard happy-path body: ET_RETURN S plus the given rows
  public static String okBody(List<Map<String, Object>> rows) {
    return returnBody('S', 'Records returned', rows);
  }

  public static String returnBody(
    String type,
    String message,
    List<Map<String, Object>> rows
  ) {
    Map<String, Object> root = new Map<String, Object>{
      'ET_RETURN' => new Map<String, Object>{
        'item' => new List<Object>{
          new Map<String, Object>{ 'TYPE' => type, 'MESSAGE' => message }
        }
      },
      'ET_RFQ_STATUS' => new Map<String, Object>{ 'item' => rows }
    };
    return JSON.serialize(root);
  }

  // ---------------------------------------------------------------- stage rules and stages (no DML, no SOQL)

  // Active OpportunityStage values as the resolver reads them (OpportunityStage records cannot be built in tests).
  // Open stages ascending by SortOrder, then the closed ones: Commercialized (never set by SAP), Hold, RFQ Dropped.
  public static Map<String, NpdStageResolver.StageInfo> stages() {
    Map<String, NpdStageResolver.StageInfo> stages = new Map<String, NpdStageResolver.StageInfo>();
    List<String> open = new List<String>{
      STAGE_FEASIBILITY_STUDY,
      STAGE_UNDER_COSTING,
      STAGE_PRICE_NEGOTIATION,
      'Drawing under approval',
      STAGE_SAMPLING,
      STAGE_RESAMPLING,
      'Samples under approval',
      'Under Commercial Molds',
      'Commercial in Pipeline'
    };
    for (Integer i = 0; i < open.size(); i++) {
      stages.put(
        open[i],
        new NpdStageResolver.StageInfo(open[i], false, (i + 1) * 10)
      );
    }
    stages.put(
      'Commercialized',
      new NpdStageResolver.StageInfo('Commercialized', true, 100)
    );
    stages.put(
      STAGE_HOLD,
      new NpdStageResolver.StageInfo(STAGE_HOLD, true, 110)
    );
    stages.put(
      STAGE_RFQ_DROPPED,
      new NpdStageResolver.StageInfo(STAGE_RFQ_DROPPED, true, 120)
    );
    return stages;
  }

  // In-memory NPD_Stage_Rule__mdt (CMDT rows cannot be inserted in tests)
  public static NPD_Stage_Rule__mdt rule(
    String stage,
    String level,
    String sapField,
    String sapValues,
    Boolean active
  ) {
    return new NPD_Stage_Rule__mdt(
      Stage__c = stage,
      Level__c = level,
      SAP_Field__c = sapField,
      SAP_Values__c = sapValues,
      Active__c = active
    );
  }

  public static NPD_Stage_Rule__mdt ruleWhen(
    NPD_Stage_Rule__mdt rule,
    String appliesField,
    String appliesValues
  ) {
    rule.Applies_When_Field__c = appliesField;
    rule.Applies_When_Values__c = appliesValues;
    return rule;
  }

  // Feasibility Study: the RFQ exists (any non-blank RFQ_ID)
  public static NPD_Stage_Rule__mdt ruleFeasibilityStudy() {
    return rule(STAGE_FEASIBILITY_STUDY, 'RFQ', 'RFQ_ID', '*', true);
  }

  // Under Costing: every feasibility that has a FEASB_STATUS is 'Completed'
  public static NPD_Stage_Rule__mdt ruleUnderCosting() {
    return rule(
      STAGE_UNDER_COSTING,
      'Feasibility',
      'FEASB_STATUS',
      'Completed',
      true
    );
  }

  public static NPD_Stage_Rule__mdt ruleHold() {
    return rule(STAGE_HOLD, 'RFQ', 'RFQ_STATUS', 'Hold', true);
  }

  public static NPD_Stage_Rule__mdt ruleRfqDropped() {
    return rule(STAGE_RFQ_DROPPED, 'RFQ', 'RFQ_STATUS', 'RFQ Dropped', true);
  }

  // ---------------------------------------------------------------- users

  public static User createUser(String profileName, String tag) {
    Profile p = [SELECT Id FROM Profile WHERE Name = :profileName LIMIT 1];
    String unique = String.valueOf(Math.abs(Crypto.getRandomInteger()));
    User u = new User(
      ProfileId = p.Id,
      LastName = 'NpdRfq ' + tag,
      Alias = 'nr' + unique.right(6),
      Email = 'npdrfq.' + tag + '.' + unique + '@example.com.invalid',
      Username = 'npdrfq.' + tag + '.' + unique + '@example.com.invalid',
      TimeZoneSidKey = 'Asia/Kolkata',
      LocaleSidKey = 'en_US',
      EmailEncodingKey = 'UTF-8',
      LanguageLocaleKey = 'en_US'
    );
    // Setup-object DML isolated in runAs to avoid MIXED_DML with the Account / Opportunity inserts
    System.runAs(new User(Id = UserInfo.getUserId())) {
      insert u;
    }
    return u;
  }

  public static User getUser(String tag) {
    String lastName = 'NpdRfq ' + tag;
    return [
      SELECT Id
      FROM User
      WHERE LastName = :lastName
      ORDER BY CreatedDate DESC
      LIMIT 1
    ];
  }

  // Opportunity read/edit through a test-only permission set, so a non-admin user can save Opportunities they own
  public static void grantOpportunityEdit(Id userId) {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      // Name and label must both be unique: this runs once per test user
      String suffix = String.valueOf(Math.abs(Crypto.getRandomInteger()));
      PermissionSet ps = new PermissionSet(
        Name = 'Npd_Rfq_Test_' + suffix,
        Label = 'Npd Rfq Test Access ' + suffix
      );
      insert ps;
      insert new ObjectPermissions(
        ParentId = ps.Id,
        SobjectType = 'Opportunity',
        PermissionsRead = true,
        PermissionsEdit = true,
        PermissionsCreate = true
      );
      insert new PermissionSetAssignment(
        PermissionSetId = ps.Id,
        AssigneeId = userId
      );
    }
  }

  // ---------------------------------------------------------------- Account / Opportunity

  public static Account createBranchAccount(String name) {
    String grouping;
    for (
      Schema.PicklistEntry e : Account.Partner_Function_Grouping__c.getDescribe()
        .getPicklistValues()
    ) {
      if (e.getLabel() == 'Branch - Sold To/Bill To/Ship To') {
        grouping = e.getValue();
      }
    }
    Account acct = new Account(
      Name = name,
      Country__c = 'IN',
      RecordTypeId = Schema.SObjectType.Account.getRecordTypeInfosByDeveloperName()
        .get('Branch')
        .getRecordTypeId(),
      Partner_Function_Grouping__c = grouping
    );
    insert acct;
    return acct;
  }

  // In-memory NPD Opportunity. The before-save flow forces StageName 'Feasibility Study' / Status__c 'NA' on insert,
  // so a different starting stage needs one update afterwards (see applyStages). rfq may be null.
  public static Opportunity buildNpdOpp(Account acct, String name, String rfq) {
    return new Opportunity(
      Name = name,
      AccountId = acct.Id,
      RecordTypeId = Schema.SObjectType.Opportunity.getRecordTypeInfosByDeveloperName()
        .get('New_Product_Development')
        .getRecordTypeId(),
      StageName = STAGE_FEASIBILITY_STUDY,
      Status__c = 'NA',
      CloseDate = Date.today().addDays(60),
      Sales_Org__c = SALES_ORG,
      Division__c = DIVISION,
      SAP_RFQ_Number__c = rfq
    );
  }

  // In-memory Existing Product / Accessories Opportunity (not NPD) that may carry an RFQ number
  public static Opportunity buildNonNpdOpp(
    Account acct,
    String name,
    String rfq
  ) {
    return new Opportunity(
      Name = name,
      AccountId = acct.Id,
      RecordTypeId = Schema.SObjectType.Opportunity.getRecordTypeInfosByDeveloperName()
        .get('Existing_Product_Accessories')
        .getRecordTypeId(),
      StageName = 'Prospect',
      Status__c = 'Gathering Inputs',
      CloseDate = Date.today().addDays(60),
      SAP_RFQ_Number__c = rfq
    );
  }

  // ONE bulk update that moves the inserted Opportunities named in stageByName to their stage (the flow forces
  // Feasibility Study on insert). The Opportunity automation costs many SOQL queries per DML, so fixtures use one
  // insert + at most one update. Run as a System Administrator: NPD_Stage_Locked_To_SAP blocks other profiles.
  public static void applyStages(
    List<Opportunity> inserted,
    Map<String, String> stageByName
  ) {
    List<Opportunity> changes = new List<Opportunity>();
    for (Opportunity o : inserted) {
      String stage = stageByName.get(o.Name);
      if (stage != null && stage != STAGE_FEASIBILITY_STUDY) {
        changes.add(new Opportunity(Id = o.Id, StageName = stage));
      }
    }
    if (!changes.isEmpty()) {
      update changes;
    }
  }

  // Inserts NPD Opportunities named '<namePrefix> n' with RFQ numbers rfqNumber(n) in ONE insert and, when stage is not
  // Feasibility Study, moves them there with ONE update. Run as a System Administrator.
  public static List<Opportunity> createNpdOpps(
    Account acct,
    String namePrefix,
    Integer count,
    String stage
  ) {
    List<Opportunity> opps = new List<Opportunity>();
    for (Integer i = 1; i <= count; i++) {
      opps.add(buildNpdOpp(acct, namePrefix + ' ' + i, rfqNumber(i)));
    }
    insert opps;
    if (stage != null && stage != STAGE_FEASIBILITY_STUDY) {
      setStage(opps, stage);
    }
    return opps;
  }

  // Existing Product / Accessories Opportunity (not NPD) that also carries an RFQ number
  public static Opportunity createNonNpdOpp(
    Account acct,
    String name,
    String rfq
  ) {
    Opportunity opp = buildNonNpdOpp(acct, name, rfq);
    insert opp;
    return opp;
  }

  // n = 1..999 -> '2025030001' .. '2025030999'
  public static String rfqNumber(Integer n) {
    return RFQ_BASE + String.valueOf(1000 + n).right(3);
  }

  public static void setStage(List<Opportunity> opps, String stage) {
    List<Opportunity> changes = new List<Opportunity>();
    for (Opportunity o : opps) {
      changes.add(new Opportunity(Id = o.Id, StageName = stage));
    }
    update changes;
  }

  // Re-reads the fields the batch / controller use (Opportunity_Id__c is an auto-number)
  public static Map<Id, Opportunity> reload(Set<Id> ids) {
    return new Map<Id, Opportunity>(
      [
        SELECT
          Id,
          Name,
          Opportunity_Id__c,
          SAP_RFQ_Number__c,
          SAP_RFQ_Status__c,
          SAP_Status_Last_Synced__c,
          StageName,
          Status__c,
          Sales_Org__c,
          Division__c,
          RecordType.DeveloperName
        FROM Opportunity
        WHERE Id IN :ids
      ]
    );
  }

  // Opportunity as read from the database, built without DML (used to test pure logic).
  // Opportunity_Id__c is an auto-number and cannot be set through the constructor.
  public static Opportunity inMemoryOpp(
    String pgpNumber,
    String rfq,
    String salesOrg,
    String division
  ) {
    Map<String, Object> raw = new Map<String, Object>{
      'attributes' => new Map<String, Object>{ 'type' => 'Opportunity' },
      'Opportunity_Id__c' => pgpNumber,
      'SAP_RFQ_Number__c' => rfq,
      'Sales_Org__c' => salesOrg,
      'Division__c' => division
    };
    return (Opportunity) JSON.deserialize(
      JSON.serialize(raw),
      Opportunity.class
    );
  }

  public static List<Error_Log__c> logs(String className) {
    return [
      SELECT
        Id,
        ClassName__c,
        MethodName__c,
        ExceptionType__c,
        ErrorMessage__c,
        RelatedToId__c
      FROM Error_Log__c
      WHERE ClassName__c = :className
      ORDER BY CreatedDate, Id
    ];
  }
}