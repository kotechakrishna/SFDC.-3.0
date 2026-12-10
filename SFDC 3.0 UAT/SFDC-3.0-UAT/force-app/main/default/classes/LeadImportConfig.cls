/**
 * LeadImportConfig
 * ----------------
 * Every Lead-specific rule for the generic import framework, ported verbatim
 * from the former LeadImportExportController: mandatory fields, the
 * Lead_MasterRecords field set as the single source of truth for template +
 * mapping, Line of Business and Salutation synonym/fuzzy matching, Name/Email/Phone/MobilePhone
 * duplicate detection, Country -> CountryCode resolution (also copied to the
 * page's Country__c picklist), blank Country/Currency defaulting (Country is
 * optional: it falls back to the importing user's country, else stays blank),
 * blank Lead Source defaulting to 'Import Lead' (optional column), and the
 * importing user as Lead owner (Lead assignment rules are not applied).
 */
public with sharing class LeadImportConfig extends ImportObjectConfig {
  private static final Set<String> VALID_SALUTATIONS = new Set<String>{
    'Mr.',
    'Mrs.',
    'Ms.',
    'Dr.',
    'Prof.',
    'Mx.'
  };
  private static final Set<String> VALID_LEAD_TYPES = new Set<String>{
    'New Product Development',
    'Existing Product',
    'Accessories'
  };
  // Lead Source applied when the import file leaves it blank (must stay an active LeadSource value).
  private static final String DEFAULT_LEAD_SOURCE = 'Import Lead';
  private static final Pattern EMAIL_PATTERN = Pattern.compile(
    '^[\\w.+-]+@[\\w-]+\\.[a-zA-Z]{2,}$'
  );

  // Extra synonyms that map common short-hand text to its LOB picklist label
  // (which prepareContext then resolves to the API value).
  private static final Map<String, List<String>> LOB_EXTRA_SYNONYMS = new Map<String, List<String>>{
    'Pharma' => new List<String>{ 'pharma' },
    'Cosmetic & Perfume' => new List<String>{
      'cosmeticperfume',
      'cosmetics',
      'cosmetic',
      'perfume'
    },
    'Food & Beverages' => new List<String>{
      'foodbeverages',
      'food',
      'beverage',
      'beverages'
    },
    'Liquor/Specialty' => new List<String>{
      'liquorspecialty',
      'liquor',
      'specialty'
    }
  };

  // Salutation variants: casing, spacing and dots are ignored ("MRS", "mrs" ->
  // "Mrs."), plus spelled-out forms. Typos are only matched for 4+ letters, so
  // short codes that are one letter apart (Mr/Ms/Mx) are never guessed. "Miss"
  // is deliberately not mapped and stays invalid.
  private static final Map<String, String> SALUTATION_SYNONYMS = buildSalutationSynonyms();

  private static Map<String, String> buildSalutationSynonyms() {
    Map<String, String> m = new Map<String, String>();
    addSyn(m, 'Mr.', new List<String>{ 'mister' });
    addSyn(m, 'Mrs.', new List<String>{ 'missus' });
    addSyn(m, 'Ms.', new List<String>());
    addSyn(m, 'Dr.', new List<String>{ 'doctor' });
    addSyn(m, 'Prof.', new List<String>{ 'professor' });
    addSyn(m, 'Mx.', new List<String>());
    return m;
  }
  private static void addSyn(
    Map<String, String> m,
    String canonical,
    List<String> synonyms
  ) {
    m.put(ImportFuzzyMatcher.normalizeKey(canonical), canonical);
    for (String s : synonyms) {
      m.put(ImportFuzzyMatcher.normalizeKey(s), canonical);
    }
  }

  // ---------------- identity ----------------

  public override String objectApiName() {
    return 'Lead';
  }
  public override String fieldSetName() {
    return 'Lead_MasterRecords';
  }

  public override List<String> mandatoryFields() {
    // LeadSource is optional: a blank value defaults to 'Import Lead' in normalizeRow.
    // Country is optional: a blank value defaults to the importing user's country
    // in normalizeRow, and stays blank when the user has none.
    return new List<String>{ 'LastName', 'Company', 'Lead_Type__c', 'LOB__c' };
  }
  public override Map<String, List<String>> mandatoryAliases() {
    return new Map<String, List<String>>{
      'LastName' => new List<String>{ 'Name' },
      'Country' => new List<String>{ 'CountryCode' }
    };
  }
  public override Map<String, String> headerAliases() {
    return new Map<String, String>{
      'mobilenumber' => 'MobilePhone',
      'mobile' => 'MobilePhone',
      'name' => 'Name'
    };
  }
  public override Set<String> templateExcludedFields() {
    return new Set<String>{ 'Status' };
  }
  public override Map<String, List<String>> importOptions() {
    Map<String, Schema.SObjectField> leadFields = Schema.SObjectType.Lead.fields.getMap();
    Map<String, List<String>> opts = new Map<String, List<String>>();
    List<String> salutations = activeEntries(
      leadFields.get('Salutation'),
      false,
      VALID_SALUTATIONS
    );
    opts.put(
      'Salutation',
      salutations.isEmpty() ? new List<String>(VALID_SALUTATIONS) : salutations
    );
    opts.put(
      'Lead_Type__c',
      activeEntries(leadFields.get('Lead_Type__c'), false, VALID_LEAD_TYPES)
    );
    opts.put('LOB__c', activeEntries(leadFields.get('LOB__c'), true, null));
    opts.put(
      'CurrencyIsoCode',
      activeEntries(leadFields.get('CurrencyIsoCode'), false, null)
    );
    opts.put('LeadSource', activeEntries(leadFields.get('LeadSource'), false, null));
    List<String> countries = activeEntries(leadFields.get('CountryCode'), true, null);
    if (!countries.isEmpty()) {
      opts.put('Country', countries);
    }
    return opts;
  }
  // Active picklist entries in picklist order (labels or values), optionally
  // limited to an allowed set. Describe only; a missing field gives an empty list.
  private static List<String> activeEntries(
    Schema.SObjectField field,
    Boolean useLabel,
    Set<String> allowed
  ) {
    List<String> result = new List<String>();
    if (field == null) {
      return result;
    }
    for (Schema.PicklistEntry entry : field.getDescribe().getPicklistValues()) {
      if (!entry.isActive()) {
        continue;
      }
      if (allowed != null && !allowed.contains(entry.getValue())) {
        continue;
      }
      result.add(useLabel ? entry.getLabel() : entry.getValue());
    }
    return result;
  }
  public override Set<String> selfManagedFields() {
    // Placed onto the Lead explicitly in applyDefaults (Name fallback,
    // constant Status, Country resolved via CountryCode, Country__c = that code).
    return new Set<String>{
      'Name',
      'LastName',
      'Status',
      'Country',
      'CountryCode',
      'Country__c'
    };
  }

  // ---------------- duplicate detection ----------------

  public override List<String> duplicateMatchFields() {
    return new List<String>{ 'Name', 'Email', 'Phone', 'MobilePhone' };
  }

  public override String duplicateKeyValue(
    ImportRow row,
    String apiName,
    ImportContext ctx
  ) {
    if (apiName == 'Name') {
      String first = row.get('FirstName');
      String last = row.get('LastName');
      if (String.isNotBlank(first) && String.isNotBlank(last)) {
        return first + ' ' + last;
      }
      if (String.isNotBlank(last)) {
        return last;
      }
      return row.get('Name');
    }
    return row.get(apiName);
  }

  // ---------------- context ----------------

  public override void prepareContext(ImportContext ctx) {
    ctx.bag.put('leadSourceValues', activePicklistValues(Lead.LeadSource));
    ctx.bag.put('currencyValues', activePicklistValues(Lead.CurrencyIsoCode));
    ctx.bag.put('kamCountryValues', activePicklistValues(Lead.Country__c));

    // Build LOB resolution map: normalized(label) -> API value,
    // normalized(value) -> API value, plus extra synonyms.
    Map<String, String> lobValueByKey = new Map<String, String>();
    Set<String> lobApiValues = new Set<String>();
    for (
      Schema.PicklistEntry pe : Lead.LOB__c.getDescribe().getPicklistValues()
    ) {
      if (pe.isActive()) {
        String apiVal = pe.getValue();
        String label = pe.getLabel();
        lobApiValues.add(apiVal);
        lobValueByKey.put(ImportFuzzyMatcher.normalizeKey(apiVal), apiVal);
        lobValueByKey.put(ImportFuzzyMatcher.normalizeKey(label), apiVal);
        // Also match "Label (Code)" pattern that users may type
        if (apiVal != label) {
          lobValueByKey.put(
            ImportFuzzyMatcher.normalizeKey(label + ' (' + apiVal + ')'),
            apiVal
          );
        }
      }
    }
    // Add extra synonyms. The synonym-label key (e.g. "Cosmetic & Perfume")
    // may not exactly match a map entry when the picklist label includes a
    // parenthetical code (e.g. "Cosmetic & Perfume (CP)"). So we find the
    // first map entry whose key starts with the normalized synonym label.
    for (String synLabel : LOB_EXTRA_SYNONYMS.keySet()) {
      String normalizedSyn = ImportFuzzyMatcher.normalizeKey(synLabel);
      String targetApiVal = lobValueByKey.get(normalizedSyn);
      if (targetApiVal == null) {
        // Prefix search: find a key that starts with the synonym label
        for (String existingKey : lobValueByKey.keySet()) {
          if (existingKey.startsWith(normalizedSyn)) {
            targetApiVal = lobValueByKey.get(existingKey);
            break;
          }
        }
      }
      if (targetApiVal != null) {
        // Also register the synonym label itself (e.g. "cosmetic & perfume" -> CP)
        lobValueByKey.put(normalizedSyn, targetApiVal);
        for (String alias : LOB_EXTRA_SYNONYMS.get(synLabel)) {
          lobValueByKey.put(ImportFuzzyMatcher.normalizeKey(alias), targetApiVal);
        }
      }
    }
    ctx.bag.put('lobValueByKey', lobValueByKey);
    ctx.bag.put('lobApiValues', lobApiValues);

    Map<String, String> countryCodeByKey = new Map<String, String>();
    for (
      Schema.PicklistEntry pe : Lead.CountryCode.getDescribe()
        .getPicklistValues()
    ) {
      if (pe.isActive()) {
        countryCodeByKey.put(
          ImportFuzzyMatcher.normalizeKey(pe.getLabel()),
          pe.getValue()
        );
        countryCodeByKey.put(
          ImportFuzzyMatcher.normalizeKey(pe.getValue()),
          pe.getValue()
        );
      }
    }
    ctx.bag.put('countryCodeByKey', countryCodeByKey);
    ctx.bag.put('stateCountryPicklistsEnabled', !countryCodeByKey.isEmpty());

    String userCountry = null;
    for (User u : [
      SELECT Country, CountryCode
      FROM User
      WHERE Id = :UserInfo.getUserId()
      LIMIT 1
    ]) {
      userCountry = String.isNotBlank(u.Country) ? u.Country : u.CountryCode;
    }
    ctx.bag.put('runningUserCountry', userCountry);
  }

  // ---------------- normalize ----------------

  public override void normalizeRow(ImportRow row, ImportContext ctx) {
    String salutation = row.get('Salutation');
    if (String.isNotBlank(salutation)) {
      row.put('Salutation', normalizeSalutation(salutation));
    }
    String lob = row.get('LOB__c');
    if (String.isNotBlank(lob)) {
      row.put('LOB__c', normalizeLineOfBusiness(lob, ctx));
    }
    if (String.isBlank(row.get('CurrencyIsoCode'))) {
      row.put('CurrencyIsoCode', UserInfo.getDefaultCurrency());
    }
    if (String.isBlank(row.get('LeadSource'))) {
      row.put('LeadSource', DEFAULT_LEAD_SOURCE);
    }
    if (String.isBlank(coalesce(row.get('Country'), row.get('CountryCode')))) {
      row.put('Country', (String) ctx.bag.get('runningUserCountry'));
    }
  }

  private String normalizeLineOfBusiness(String rawValue, ImportContext ctx) {
    String trimmed = rawValue.trim();
    Map<String, String> lobValueByKey = (Map<String, String>) ctx.bag.get(
      'lobValueByKey'
    );
    // Direct match on API value
    Set<String> lobApiValues = (Set<String>) ctx.bag.get('lobApiValues');
    if (lobApiValues.contains(trimmed)) {
      return trimmed;
    }
    // Resolve via normalized key (matches label, value, label+code, or synonym)
    String resolved = lobValueByKey.get(
      ImportFuzzyMatcher.normalizeKey(trimmed)
    );
    return resolved != null ? resolved : trimmed;
  }

  // Unmatched values are returned as-is so validation reports them as invalid.
  private String normalizeSalutation(String rawValue) {
    String trimmed = rawValue.trim();
    if (VALID_SALUTATIONS.contains(trimmed)) {
      return trimmed;
    }
    String match = ImportFuzzyMatcher.bestUnambiguousMatch(
      trimmed,
      SALUTATION_SYNONYMS
    );
    return match != null ? match : trimmed;
  }

  // ---------------- validation ----------------

  public override String mandatoryValue(
    ImportRow row,
    String apiName,
    ImportContext ctx
  ) {
    if (apiName == 'LastName') {
      return coalesce(row.get('LastName'), row.get('Name'));
    }
    if (apiName == 'Country') {
      return coalesce(row.get('Country'), row.get('CountryCode'));
    }
    return row.get(apiName);
  }

  public override List<String> extraValidations(
    ImportRow row,
    ImportContext ctx
  ) {
    List<String> errors = new List<String>();
    Set<String> currencyValues = (Set<String>) ctx.bag.get('currencyValues');
    Set<String> leadSourceValues = (Set<String>) ctx.bag.get(
      'leadSourceValues'
    );
    Map<String, String> countryCodeByKey = (Map<String, String>) ctx.bag.get(
      'countryCodeByKey'
    );
    Boolean picklistsEnabled = (Boolean) ctx.bag.get(
      'stateCountryPicklistsEnabled'
    );

    String salutation = row.get('Salutation');
    if (
      String.isNotBlank(salutation) && !VALID_SALUTATIONS.contains(salutation)
    ) {
      errors.add('Invalid Salutation value: "' + salutation + '".');
    }
    String leadType = row.get('Lead_Type__c');
    if (String.isNotBlank(leadType) && !VALID_LEAD_TYPES.contains(leadType)) {
      errors.add('Invalid Lead Type value: "' + leadType + '".');
    }
    String lob = row.get('LOB__c');
    Set<String> lobApiValues = (Set<String>) ctx.bag.get('lobApiValues');
    if (String.isNotBlank(lob) && !lobApiValues.contains(lob)) {
      errors.add('Invalid Line of Business value: "' + lob + '".');
    }
    String currencyValue = row.get('CurrencyIsoCode');
    if (
      String.isNotBlank(currencyValue) &&
      !currencyValues.contains(currencyValue)
    ) {
      errors.add('Invalid Lead Currency value: "' + currencyValue + '".');
    }
    String leadSource = row.get('LeadSource');
    if (
      String.isNotBlank(leadSource) && !leadSourceValues.contains(leadSource)
    ) {
      errors.add('Invalid Lead Source value: "' + leadSource + '".');
    }
    String country = coalesce(row.get('Country'), row.get('CountryCode'));
    if (
      String.isNotBlank(country) &&
      picklistsEnabled &&
      !countryCodeByKey.containsKey(ImportFuzzyMatcher.normalizeKey(country))
    ) {
      errors.add('Invalid Country value: "' + country + '".');
    }
    String email = row.get('Email');
    if (String.isNotBlank(email) && !EMAIL_PATTERN.matcher(email).matches()) {
      errors.add('Invalid Email format: "' + email + '".');
    }
    // 2026-09-10: "phone or mobile required" check disabled on import, alongside
    // deactivating the org validation rule Lead.Mobile_Phone_Validation. Re-enable
    // both together if the business restores the requirement.
    // if (String.isBlank(row.get('Phone')) && String.isBlank(row.get('MobilePhone'))) {
    //     errors.add('A Lead must have at least one of Mobile Number or Phone (validation rule Mobile_Phone_Validation).');
    // }
    return errors;
  }

  // ---------------- build ----------------

  public override void applyDefaults(
    SObject record,
    ImportRow row,
    ImportContext ctx
  ) {
    Lead lead = (Lead) record;
    lead.LastName = coalesce(row.get('LastName'), row.get('Name'));
    lead.Status = 'Not Contacted';
    // The importing user owns every imported lead; the Lead assignment rules
    // (Country + Line of Business queues) are deliberately not applied.
    lead.OwnerId = UserInfo.getUserId();

    Boolean picklistsEnabled = (Boolean) ctx.bag.get(
      'stateCountryPicklistsEnabled'
    );
    Map<String, String> countryCodeByKey = (Map<String, String>) ctx.bag.get(
      'countryCodeByKey'
    );
    String country = coalesce(row.get('Country'), row.get('CountryCode'));
    String countryCode;
    if (picklistsEnabled) {
      countryCode = String.isBlank(country)
        ? null
        : countryCodeByKey.get(ImportFuzzyMatcher.normalizeKey(country));
      lead.CountryCode = countryCode;
    } else {
      lead.Country = String.isBlank(country) ? null : country;
      countryCode = lead.Country;
    }
    // The record page captures country in the restricted Country__c (KAM_Country ISO
    // codes); fill it with the same code so imported leads show/convert like UI leads.
    Set<String> kamCountryValues = (Set<String>) ctx.bag.get(
      'kamCountryValues'
    );
    if (
      String.isNotBlank(countryCode) && kamCountryValues.contains(countryCode)
    ) {
      lead.Country__c = countryCode;
    }
  }

  public override String displayName(ImportRow row) {
    String first = row.get('FirstName');
    String last = row.get('LastName');
    if (String.isNotBlank(first) && String.isNotBlank(last)) {
      return first + ' ' + last;
    }
    if (String.isNotBlank(last)) {
      return last;
    }
    if (String.isNotBlank(row.get('Name'))) {
      return row.get('Name');
    }
    if (String.isNotBlank(row.get('Company'))) {
      return row.get('Company');
    }
    return row.rowNumber != null ? 'Row ' + row.rowNumber : null;
  }
}