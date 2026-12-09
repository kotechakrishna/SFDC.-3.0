/**
 * AccountImportExportController
 * ------------------------------
 * Backend for the "accountUpdateExport" LWC (exposed as both a record-page
 * component and a Quick Action on Account). Handles server-side
 * (authoritative) validation and DML for updating the single Account the
 * component is currently open on, and retrieval of that Account's field
 * values for PDF export.
 *
 * PDF export is driven entirely by the Account "Export Records" Field Set
 * (API name Export_Records — see PDF_FIELD_SET_NAME below) — which fields
 * appear on the PDF, their order, and their labels are whatever an admin has
 * configured there, so adding/removing/reordering fields in Setup changes
 * the PDF with no Apex/LWC change or deployment required.
 *
 * CSV update (template columns and the fields an upload may write) is driven
 * by the Account "CSV Template Fields" Field Set (CSV_TEMPLATE_FIELD_SET_NAME
 * below). Field type and FLS/updateable checks are resolved at runtime off
 * the object's own Schema describe rather than hard-coded per field.
 *
 * Security: runs "with sharing" and always targets the Account whose Id was
 * passed in from the record page context — nothing in the uploaded CSV can
 * redirect the update to a different record or create a new one. Checks
 * object/field level CRUD/FLS before any DML or query, and never trusts
 * client-side validation alone.
 */
public with sharing class AccountImportExportController {
  // Account Field Set that defines the CSV template columns and the only
  // fields an upload may write (Setup > Object Manager > Account > Field
  // Sets > CSV Template Fields).
  private static final String CSV_TEMPLATE_FIELD_SET_NAME = 'CSV_Template_Fields';

  // Never written from a CSV even if an admin adds them to the field set:
  // Name/Owner (renaming or reassigning belongs in a direct edit), the
  // SAP-managed fields, and Account Status (which gates this tool).
  private static final Set<String> NEVER_UPDATABLE_FIELDS = new Set<String>{
    'Name',
    'OwnerId',
    'AccountNumber',
    'Record_Type_Name__c',
    'SAP_Error__c',
    'Accout_Status__c'
  };

  // Name of the Account Field Set that drives PDF export (Setup > Object
  // Manager > Account > Field Sets > Export Records). Whatever fields an
  // admin adds, removes, or reorders there is exactly what the PDF shows —
  // no Apex/LWC change needed.
  private static final String PDF_FIELD_SET_NAME = 'Export_Records';

  // Account Status (Accout_Status__c) values whose Accounts are export-only:
  // no CSV update, only Download PDF. Every other status can be updated.
  // Kept in sync with the LWC's EXPORT_ONLY_STATUSES, which only hides the
  // Upload card; this Set is the server-side enforcement.
  @TestVisible
  private static final Set<String> EXPORT_ONLY_STATUSES = new Set<String>{
    'Active'
  };
  @TestVisible
  private static final String EXPORT_ONLY_MESSAGE = 'Active Accounts cannot be updated through CSV/Excel; you can still export it as a PDF.';

  // How many valid labels an invalid-picklist-value error lists.
  private static final Integer MAX_PICKLIST_LABELS_IN_ERROR = 15;

  // Picklists that also accept fuzzy matches (e.g. "Cosmetic" -> "Cosmetic &
  // Perfume"). Kept to fields with a few clearly distinct values; long lists
  // of similar names (Country, Region, Sales District) stay exact-match only.
  private static final Set<String> FUZZY_PICKLIST_FIELDS = new Set<String>{
    'Line_of_Business__c'
  };

  // ---------------- Wrapper / DTO classes ----------------

  // A single uploaded row: raw string values keyed by Account field API name.
  public class AccountUpdateRow {
    @AuraEnabled
    public Map<String, String> fieldValues;
  }

  public class AccountUpdateResult {
    @AuraEnabled
    public Boolean success;
    @AuraEnabled
    public String accountName;
    @AuraEnabled
    public String errorMessage;
    @AuraEnabled
    public Integer updatedFieldCount;
  }

  // One row on the exported PDF — label/value/type come straight from the
  // field set member, so the LWC never needs to know field API names.
  public class ExportField {
    @AuraEnabled
    public String apiName;
    @AuraEnabled
    public String label;
    @AuraEnabled
    public String fieldType;
    @AuraEnabled
    public String value;
  }

  public class AccountExportResult {
    @AuraEnabled
    public String accountName;
    @AuraEnabled
    public String fieldSetLabel;
    @AuraEnabled
    public List<ExportField> fields;
  }

  // One CSV template column.
  public class TemplateField {
    @AuraEnabled
    public String apiName;
    @AuraEnabled
    public String label;
  }

  // ---------------- CSV template ----------------

  // CSV template columns, in field set order: every CSV_Template_Fields
  // member the running user can edit, minus NEVER_UPDATABLE_FIELDS.
  @AuraEnabled(cacheable=true)
  public static List<TemplateField> getCsvTemplateFields() {
    List<TemplateField> result = new List<TemplateField>();
    for (Schema.FieldSetMember member : csvTemplateMembers()) {
      TemplateField tf = new TemplateField();
      tf.apiName = member.getFieldPath();
      tf.label = member.getLabel();
      result.add(tf);
    }
    return result;
  }

  private static List<Schema.FieldSetMember> csvTemplateMembers() {
    Schema.FieldSet fieldSet = Schema.SObjectType.Account.fieldSets.getMap()
      .get(CSV_TEMPLATE_FIELD_SET_NAME);
    if (fieldSet == null) {
      throw new AuraHandledException(
        'The Account field set "' +
          CSV_TEMPLATE_FIELD_SET_NAME +
          '" was not found. Please contact your Salesforce administrator.'
      );
    }
    List<Schema.FieldSetMember> members = new List<Schema.FieldSetMember>();
    for (Schema.FieldSetMember member : fieldSet.getFields()) {
      String apiName = member.getFieldPath();
      if (NEVER_UPDATABLE_FIELDS.contains(apiName) || apiName.contains('.')) {
        continue; // protected field, or a field on a related object
      }
      if (!member.getSObjectField().getDescribe().isUpdateable()) {
        continue; // formula/read-only field, or no FLS to edit it
      }
      members.add(member);
    }
    return members;
  }

  // ---------------- Update ----------------

  // Updates ONLY the Account identified by accountId (the record the LWC is
  // currently open on). accountId always comes from the trusted recordId the
  // component receives from the Lightning record page — never from the CSV
  // itself — so this can never create a new Account or touch another one.
  @AuraEnabled
  public static AccountUpdateResult updateAccountFromCsv(
    Id accountId,
    String rowJson
  ) {
    if (
      accountId == null ||
      accountId.getSObjectType() != Account.SObjectType
    ) {
      throw new AuraHandledException(
        'A valid Account record must be open to update it.'
      );
    }
    if (!Schema.sObjectType.Account.isUpdateable()) {
      throw new AuraHandledException(
        'You do not have permission to update Account records. Please contact your Salesforce administrator.'
      );
    }

    AccountUpdateRow row;
    try {
      row = String.isNotBlank(rowJson)
        ? (AccountUpdateRow) JSON.deserialize(rowJson, AccountUpdateRow.class)
        : null;
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to parse the uploaded row: ' + e.getMessage()
      );
    }

    AccountUpdateResult result = new AccountUpdateResult();

    // Status gate: checked against the record's current status, never the
    // CSV (Accout_Status__c is in NEVER_UPDATABLE_FIELDS).
    List<Account> current = [
      SELECT Accout_Status__c
      FROM Account
      WHERE Id = :accountId
      WITH SECURITY_ENFORCED
      LIMIT 1
    ];
    if (current.isEmpty()) {
      throw new AuraHandledException(
        'The Account could not be found or you do not have access to it.'
      );
    }
    if (EXPORT_ONLY_STATUSES.contains(current[0].Accout_Status__c)) {
      result.success = false;
      result.errorMessage = EXPORT_ONLY_MESSAGE;
      return result;
    }

    if (row == null || row.fieldValues == null || row.fieldValues.isEmpty()) {
      result.success = false;
      result.errorMessage = 'No recognized Account fields were found in the uploaded file.';
      return result;
    }

    // Server-side allow-list: only CSV_Template_Fields members the user can
    // edit (see csvTemplateMembers). Anything else in the row is ignored.
    Map<String, Schema.DescribeFieldResult> allowedFields = new Map<String, Schema.DescribeFieldResult>();
    for (Schema.FieldSetMember member : csvTemplateMembers()) {
      allowedFields.put(
        member.getFieldPath(),
        member.getSObjectField().getDescribe()
      );
    }

    List<String> errors = new List<String>();
    Account acc = new Account(Id = accountId);
    Integer appliedCount = 0;

    for (String apiName : row.fieldValues.keySet()) {
      Schema.DescribeFieldResult dfr = allowedFields.get(apiName);
      if (dfr == null) {
        continue;
      }
      String rawValue = row.fieldValues.get(apiName);
      if (String.isBlank(rawValue)) {
        continue; // blank cells leave the existing value untouched (partial update)
      }
      String trimmedValue = rawValue.trim();
      try {
        acc.put(apiName, convertValue(trimmedValue, dfr));
        appliedCount++;
      } catch (Exception e) {
        errors.add(dfr.getLabel() + ': ' + e.getMessage());
      }
    }

    if (!errors.isEmpty()) {
      result.success = false;
      result.errorMessage = String.join(errors, '; ');
      return result;
    }

    if (appliedCount == 0) {
      result.success = false;
      result.errorMessage = 'No recognized Account fields were found in the uploaded file.';
      return result;
    }

    try {
      update acc;
    } catch (DmlException e) {
      result.success = false;
      result.errorMessage = e.getDmlMessage(0);
      return result;
    }

    Account refreshed = [
      SELECT Name
      FROM Account
      WHERE Id = :accountId
      WITH SECURITY_ENFORCED
      LIMIT 1
    ];

    result.success = true;
    result.accountName = refreshed.Name;
    result.updatedFieldCount = appliedCount;
    return result;
  }

  // Converts a raw string cell into the Apex type its target field expects,
  // so SObject.put() doesn't throw an opaque "invalid conversion" error.
  // Unrecognized/unsupported types (including Reference/lookup fields, which
  // accept a raw Salesforce Id as a String) fall through as plain strings.
  private static Object convertValue(
    String trimmedValue,
    Schema.DescribeFieldResult dfr
  ) {
    Schema.DisplayType dt = dfr.getType();

    if (dt == Schema.DisplayType.BOOLEAN) {
      String lower = trimmedValue.toLowerCase();
      if (lower == 'true' || lower == 'yes' || lower == '1') {
        return true;
      }
      if (lower == 'false' || lower == 'no' || lower == '0') {
        return false;
      }
      throw new IllegalArgumentException(
        'Invalid checkbox value "' + trimmedValue + '" (use true/false).'
      );
    }

    if (
      dt == Schema.DisplayType.CURRENCY ||
      dt == Schema.DisplayType.DOUBLE ||
      dt == Schema.DisplayType.PERCENT
    ) {
      try {
        return Decimal.valueOf(trimmedValue.replace(',', ''));
      } catch (Exception e) {
        throw new IllegalArgumentException(
          'Invalid number "' + trimmedValue + '".'
        );
      }
    }

    if (dt == Schema.DisplayType.DATE) {
      try {
        return Date.parse(trimmedValue);
      } catch (Exception e) {
        throw new IllegalArgumentException(
          'Invalid date "' +
            trimmedValue +
            '" — use the ' +
            Date.today().format() +
            ' format.'
        );
      }
    }

    if (dt == Schema.DisplayType.DATETIME) {
      try {
        return Datetime.parse(trimmedValue);
      } catch (Exception e) {
        throw new IllegalArgumentException(
          'Invalid date/time "' + trimmedValue + '".'
        );
      }
    }

    if (dt == Schema.DisplayType.PICKLIST) {
      return toPicklistValue(trimmedValue, dfr);
    }

    if (dt == Schema.DisplayType.MULTIPICKLIST) {
      List<String> values = new List<String>();
      for (String part : trimmedValue.split(';')) {
        if (String.isNotBlank(part)) {
          values.add(toPicklistValue(part.trim(), dfr));
        }
      }
      return String.join(values, ';');
    }

    Integer maxLength = dfr.getLength();
    if (maxLength > 0 && trimmedValue.length() > maxLength) {
      throw new IllegalArgumentException(
        'Value exceeds maximum length of ' + maxLength + ' characters.'
      );
    }
    return trimmedValue;
  }

  // One active picklist option (label shown to users, API value stored).
  @TestVisible
  private class PicklistOption {
    public String label;
    public String value;
    @TestVisible
    PicklistOption(String label, String value) {
      this.label = label;
      this.value = value;
    }
  }

  // Users type picklist labels (what the record page and PDF show, e.g.
  // "India East"), but restricted picklists only accept the stored API value
  // (e.g. "Z001"). Matches the cell against active values by label or API
  // value, case-insensitively, and returns the API value. Fields in
  // FUZZY_PICKLIST_FIELDS then try a fuzzy match (see fuzzyPicklistMatches).
  // Unmatched values fail with a readable list of valid labels on restricted
  // picklists, and pass through unchanged on unrestricted ones.
  // Dependent-picklist combinations (e.g. Region for a Country) are still
  // checked by the DML.
  @TestVisible
  private static String toPicklistValue(
    String cellValue,
    Schema.DescribeFieldResult dfr
  ) {
    String wanted = cellValue.toLowerCase();
    List<PicklistOption> options = new List<PicklistOption>();
    List<String> validLabels = new List<String>();
    for (Schema.PicklistEntry entry : dfr.getPicklistValues()) {
      if (!entry.isActive()) {
        continue;
      }
      if (
        entry.getValue().toLowerCase() == wanted ||
        entry.getLabel().toLowerCase() == wanted
      ) {
        return entry.getValue();
      }
      options.add(new PicklistOption(entry.getLabel(), entry.getValue()));
      validLabels.add(entry.getLabel());
    }
    if (FUZZY_PICKLIST_FIELDS.contains(dfr.getName())) {
      List<PicklistOption> matches = fuzzyPicklistMatches(cellValue, options);
      if (matches.size() == 1) {
        return matches[0].value;
      }
      if (matches.size() > 1) {
        List<String> matchedLabels = new List<String>();
        for (PicklistOption option : matches) {
          matchedLabels.add(option.label);
        }
        throw new IllegalArgumentException(
          '"' +
            cellValue +
            '" matches more than one value: ' +
            String.join(matchedLabels, ', ') +
            '. Please enter the full value.'
        );
      }
    }
    if (!dfr.isRestrictedPicklist()) {
      return cellValue;
    }
    Integer shown = Math.min(validLabels.size(), MAX_PICKLIST_LABELS_IN_ERROR);
    List<String> sample = new List<String>();
    for (Integer i = 0; i < shown; i++) {
      sample.add(validLabels[i]);
    }
    throw new IllegalArgumentException(
      '"' +
        cellValue +
        '" is not a valid value. Use one of: ' +
        String.join(sample, ', ') +
        (validLabels.size() > shown ? ', …' : '') +
        '.'
    );
  }

  // Fuzzy picklist match, used only after an exact label/API value match
  // fails. An option matches when either:
  //  - the cell, stripped to letters/digits, equals the short code in the
  //    option's API value brackets ("F&B" / "fb" -> "Food & Beverages (FB)"),
  //    or its stripped label/API value; or
  //  - every word in the cell matches a word of the option's label/API value
  //    (see wordsMatch), e.g. "Cosmetic", "cosmetics and perfume".
  // "&" and "and" are ignored as words. Returns every matching option; the
  // caller only accepts exactly one.
  @TestVisible
  private static List<PicklistOption> fuzzyPicklistMatches(
    String cellValue,
    List<PicklistOption> options
  ) {
    List<PicklistOption> matches = new List<PicklistOption>();
    String cellCompact = compactText(cellValue);
    List<String> cellWords = picklistWords(cellValue);
    if (String.isBlank(cellCompact)) {
      return matches;
    }
    for (PicklistOption option : options) {
      if (
        cellCompact == shortCode(option.value) ||
        cellCompact == compactText(option.label) ||
        cellCompact == compactText(option.value)
      ) {
        matches.add(option);
        continue;
      }
      if (cellWords.isEmpty()) {
        continue;
      }
      List<String> optionWords = picklistWords(option.label);
      optionWords.addAll(picklistWords(option.value));
      Boolean allWordsMatch = true;
      for (String cellWord : cellWords) {
        Boolean found = false;
        for (String optionWord : optionWords) {
          if (wordsMatch(cellWord, optionWord)) {
            found = true;
            break;
          }
        }
        if (!found) {
          allWordsMatch = false;
          break;
        }
      }
      if (allWordsMatch) {
        matches.add(option);
      }
    }
    return matches;
  }

  // Two words match when equal; when one starts with the other and the
  // shorter has 3+ letters ("cosmetics"/"cosmetic", "bev"/"beverages",
  // "pharmaceutical"/"pharma"); or when both are 5+ letters with a small
  // typo (1 edit up to 7 letters, 2 edits for longer words, e.g.
  // "speciality"/"specialty", "cosmetc"/"cosmetic").
  @TestVisible
  private static Boolean wordsMatch(String a, String b) {
    if (a == b) {
      return true;
    }
    Integer shorter = Math.min(a.length(), b.length());
    if (shorter >= 3 && (a.startsWith(b) || b.startsWith(a))) {
      return true;
    }
    if (shorter >= 5) {
      Integer allowedEdits = Math.max(a.length(), b.length()) >= 8 ? 2 : 1;
      return a.getLevenshteinDistance(b) <= allowedEdits;
    }
    return false;
  }

  // Lowercase words of a picklist label/value, "&" and "and" removed.
  private static List<String> picklistWords(String text) {
    List<String> words = new List<String>();
    String cleaned = (text == null ? '' : text.toLowerCase())
      .replaceAll('[^a-z0-9]+', ' ')
      .trim();
    if (String.isBlank(cleaned)) {
      return words;
    }
    for (String word : cleaned.split(' ')) {
      if (word != 'and') {
        words.add(word);
      }
    }
    return words;
  }

  // Lowercase letters/digits only ("F&B" -> "fb"), "and" removed.
  private static String compactText(String text) {
    return String.join(picklistWords(text), '');
  }

  // Short code in brackets at the end of an API value ("Pharma (PH)" -> "ph").
  private static String shortCode(String value) {
    Matcher m = Pattern.compile('\\(([^)]+)\\)\\s*$')
      .matcher(value == null ? '' : value);
    return m.find() ? compactText(m.group(1)) : null;
  }

  // ---------------- Export ----------------

  // Returns the current Account's Name plus one ExportField per member of
  // the PDF_FIELD_SET_NAME field set, in the field set's configured order.
  // No field API names are hard-coded here: the field set is the single
  // source of truth for which fields appear on the PDF, their labels, and
  // their order, so an admin can add/remove/reorder fields in Setup and the
  // PDF picks it up on the next export with no code change.
  @AuraEnabled(cacheable=true)
  public static AccountExportResult exportAccountDetail(Id accountId) {
    if (!Schema.sObjectType.Account.isAccessible()) {
      throw new AuraHandledException(
        'You do not have permission to view Account records. Please contact your Salesforce administrator.'
      );
    }
    if (
      accountId == null ||
      accountId.getSObjectType() != Account.SObjectType
    ) {
      throw new AuraHandledException(
        'No Account record is available to export.'
      );
    }

    Schema.FieldSet fieldSet = Schema.SObjectType.Account.fieldSets.getMap()
      .get(PDF_FIELD_SET_NAME);
    if (fieldSet == null) {
      throw new AuraHandledException(
        'The "' +
          PDF_FIELD_SET_NAME +
          '" field set is not configured on Account. Ask your Salesforce administrator to create it under Object Manager > Account > Field Sets to control which fields appear on the exported PDF.'
      );
    }
    List<Schema.FieldSetMember> members = fieldSet.getFields();

    // Picklists/multi-select picklists store the option's underlying API
    // value (e.g. "BP05"), not the display label an admin configured
    // (e.g. "Branch - Only Ship To") — those can legitimately differ.
    // toLabel() resolves the label instead, so it's queried under a
    // generated alias per such field and swapped in below.
    Set<String> queryFields = new Set<String>{ 'Id', 'Name' };
    Map<String, String> labelAliasByFieldPath = new Map<String, String>();
    Integer aliasIndex = 0;
    for (Schema.FieldSetMember member : members) {
      String path = member.getFieldPath();
      Schema.DisplayType fieldType = member.getType();
      if (
        fieldType == Schema.DisplayType.PICKLIST ||
        fieldType == Schema.DisplayType.MULTIPICKLIST
      ) {
        String alias = 'picklistLabel' + aliasIndex;
        aliasIndex++;
        labelAliasByFieldPath.put(path, alias);
        queryFields.add('toLabel(' + path + ') ' + alias);
      } else {
        queryFields.add(path);
      }
    }

    String query =
      'SELECT ' +
      String.join(new List<String>(queryFields), ', ') +
      ' FROM Account WHERE Id = :accountId WITH SECURITY_ENFORCED LIMIT 1';
    List<Account> results;
    try {
      results = Database.query(query);
    } catch (Exception e) {
      throw new AuraHandledException(
        'Unable to retrieve the fields configured in the "' +
          PDF_FIELD_SET_NAME +
          '" field set: ' +
          e.getMessage()
      );
    }
    if (results.isEmpty()) {
      throw new AuraHandledException(
        'Account not found or you do not have access to it.'
      );
    }
    Account acc = results[0];

    AccountExportResult result = new AccountExportResult();
    result.accountName = acc.Name;
    result.fieldSetLabel = fieldSet.getLabel();
    result.fields = new List<ExportField>();
    for (Schema.FieldSetMember member : members) {
      String path = member.getFieldPath();
      String alias = labelAliasByFieldPath.get(path);
      ExportField field = new ExportField();
      field.apiName = path;
      field.label = member.getLabel();
      field.fieldType = mapDisplayType(member.getType());
      field.value = stringifyValue(
        alias != null ? acc.get(alias) : getValueByPath(acc, path)
      );
      result.fields.add(field);
    }
    return result;
  }

  // Resolves a field set member's (possibly relationship-qualified, e.g.
  // "Parent.Name") path against the queried record — lets the PDF follow a
  // lookup field to a related record's value with no per-field special-casing.
  private static Object getValueByPath(SObject record, String path) {
    List<String> parts = path.split('\\.');
    SObject current = record;
    for (Integer i = 0; i < parts.size() - 1; i++) {
      current = current == null ? null : current.getSObject(parts[i]);
    }
    return current == null ? null : current.get(parts[parts.size() - 1]);
  }

  // Maps a field's Schema display type to the lightweight type key the LWC
  // uses to format values for the PDF (number grouping, Yes/No for
  // checkboxes) — generic so any field type an admin adds to the field set
  // renders sensibly with no code change.
  private static String mapDisplayType(Schema.DisplayType dt) {
    if (dt == Schema.DisplayType.BOOLEAN) {
      return 'boolean';
    }
    if (
      dt == Schema.DisplayType.CURRENCY ||
      dt == Schema.DisplayType.PERCENT ||
      dt == Schema.DisplayType.DOUBLE ||
      dt == Schema.DisplayType.INTEGER ||
      dt == Schema.DisplayType.LONG
    ) {
      return 'number';
    }
    return 'string';
  }

  private static String stringifyValue(Object rawValue) {
    if (rawValue == null) {
      return null;
    }
    if (rawValue instanceof Boolean) {
      return ((Boolean) rawValue) ? 'true' : 'false';
    }
    return String.valueOf(rawValue);
  }
}