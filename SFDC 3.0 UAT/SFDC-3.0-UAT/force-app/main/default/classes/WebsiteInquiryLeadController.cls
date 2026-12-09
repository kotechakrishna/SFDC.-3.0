/**
 * Controller for the Website Inquiry to Lead LWC (websiteInquiryToLead), which runs in the
 * Outlook Integration email application pane (lightning__Inbox target).
 *
 * Flow: the LWC passes the open email's subject and body to parseInquiry(), which recognises a
 * website "Write to Us" inquiry and extracts its values into a Lead-shaped DTO. The user reviews /
 * edits the values (Lead Type is always picked by the user) and clicks Accept, which calls
 * createLead(). Reject is client-side only - nothing is written.
 *
 * Configuration: everything website-specific (subject phrases, email labels -> Lead fields,
 * website "Interested In" text -> Lead Line of Business) lives in Website_Inquiry_Mapping__mdt
 * and is read in exactly one place (loadMappings), so website label changes need no code change.
 * A site whose subject has no fixed text is recognised by a Body phrase instead, and an Exclude
 * label (e.g. "Job Role" on a job application sent through the same form) means "not an inquiry".
 * Only a fixed whitelist of Lead fields (ALLOWED_TARGETS) can be filled from the email, whatever
 * the metadata says.
 *
 * Parsing: works on HTML and plain-text bodies. HTML is flattened to lines without regex
 * backtracking (indexOf scan), so large Outlook bodies cannot trip "Regex too complicated".
 * A line equal to a configured label (case-insensitive, optional trailing colon) starts that
 * field; the following lines are its value until the next label, a reply/forward separator or
 * the end. "Label: value" on one line is also supported. Content before the first label
 * (forward headers, external-email banners) is ignored. Forwarded / replied emails (Outlook header
 * block, Gmail / Apple Mail markers, ">" quoted plain text) are split into sections and the
 * section holding the inquiry is used (see extractValues). Outlook can pass a forwarded message as
 * one run-together line; that is split back at header names and labels (toLinesSplitAtLabels).
 *
 * Security: the class runs "with sharing". The Lead is inserted with AccessLevel.USER_MODE (CRUD
 * and FLS enforced) and duplicate details are queried WITH USER_MODE, so the user only sees
 * duplicates they already have access to. The org's default Lead assignment rule is applied and
 * duplicate rules are honoured: allowSave is only true after the user confirms "Create Anyway".
 */
public with sharing class WebsiteInquiryLeadController {

    @TestVisible private static final String LEAD_SOURCE_WEBSITE = 'Website';
    @TestVisible private static final String COMPANY_NOT_PROVIDED = '[not provided]';
    @TestVisible private static final String MAPPING_TYPE_SUBJECT = 'Subject';
    @TestVisible private static final String MAPPING_TYPE_FIELD = 'Field';
    @TestVisible private static final String MAPPING_TYPE_LOB = 'LOB';
    @TestVisible private static final String MAPPING_TYPE_COUNTRY = 'Country';
    // A body line that identifies the site when the subject carries no fixed text (PGP Ceylon form).
    @TestVisible private static final String MAPPING_TYPE_BODY = 'Body';
    // A label that marks a form email that is not a sales inquiry (e.g. a job application).
    @TestVisible private static final String MAPPING_TYPE_EXCLUDE = 'Exclude';
    // Text that starts the website's footer ("This e-mail was sent from a contact form on...",
    // "© PGP Glass Ceylon PLC"). Outlook can pass the body without line breaks, so the footer
    // can follow the message on the same line; the value is cut where it starts.
    @TestVisible private static final String MAPPING_TYPE_FOOTER = 'Footer';

    // Lead fields an email label may fill. "Name" is split into FirstName/LastName.
    private static final String TARGET_NAME = 'Name';
    private static final String TARGET_COMPANY = 'Company';
    private static final String TARGET_EMAIL = 'Email';
    private static final String TARGET_MOBILE = 'MobilePhone';
    private static final String TARGET_PHONE = 'Phone';
    private static final String TARGET_LOB = 'LOB__c';
    private static final String TARGET_DESCRIPTION = 'Description';
    private static final String TARGET_WEBSITE = 'Website';
    private static final String TARGET_CITY = 'City';
    private static final String TARGET_COUNTRY = 'Country__c';
    private static final String TARGET_REQUIRED_QUANTITY = 'Required_Quantity__c';
    @TestVisible
    private static final Set<String> ALLOWED_TARGETS = new Set<String>{
        TARGET_NAME, TARGET_COMPANY, TARGET_EMAIL, TARGET_MOBILE, TARGET_PHONE, TARGET_LOB, TARGET_DESCRIPTION,
        TARGET_WEBSITE, TARGET_CITY, TARGET_COUNTRY, TARGET_REQUIRED_QUANTITY
    };

    // Lead field lengths (standard fields) - values are trimmed to fit so the insert never fails on length.
    private static final Integer MAX_FIRST_NAME = 40;
    private static final Integer MAX_LAST_NAME = 80;
    private static final Integer MAX_COMPANY = 255;
    private static final Integer MAX_EMAIL = 80;
    private static final Integer MAX_PHONE = 40;
    private static final Integer MAX_DESCRIPTION = 32000;
    private static final Integer MAX_WEBSITE = 255;
    private static final Integer MAX_CITY = 40;
    private static final Integer MAX_REQUIRED_QUANTITY = 50;
    private static final Integer MAX_INTERESTED_IN = 100;

    // HTML tags that end a visual line; every other tag is dropped without a break.
    private static final Set<String> LINE_BREAK_TAGS = new Set<String>{
        'br', 'p', 'div', 'tr', 'td', 'th', 'li', 'ul', 'ol', 'table', 'tbody', 'thead', 'blockquote',
        'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'pre'
    };
    // HTML elements whose whole content is skipped (never visible text).
    private static final Set<String> SKIPPED_CONTENT_TAGS = new Set<String>{ 'style', 'script', 'head', 'title' };
    // Lines (normalized, lower-case prefixes) that introduce a forwarded/quoted original message;
    // each starts a new section of the body (see extractValues).
    private static final List<String> FORWARD_MARKERS = new List<String>{
        'begin forwarded message', '-----original message', '---------- forwarded message', '-------- original message'
    };
    // Outlook forwards/replies have no marker text, only a header block: "From:" followed within a few
    // lines by "Sent:"/"Date:" and "Subject:" (Gmail and Apple Mail use the same block under their marker).
    private static final String HEADER_FROM = 'from:';
    private static final List<String> HEADER_DATE = new List<String>{ 'sent:', 'date:' };
    private static final String HEADER_SUBJECT = 'subject:';
    private static final Integer HEADER_BLOCK_LINES = 8;
    // Header names as mail clients write them, and the forward markers: where a body that arrives
    // without line breaks is split back into lines (see toLinesSplitAtLabels).
    private static final Pattern HEADER_START_PATTERN = Pattern.compile(
        '(From:|Sent:|Date:|To:|Cc:|Subject:|(?i:begin forwarded message|-----original message'
        + '|---------- forwarded message|-------- original message))');
    // Divider lines that end the current field value.
    private static final List<String> FIELD_TERMINATORS = new List<String>{ '__________' };
    // Whole lines that end the current field: the "--" signature delimiter before the PGP First
    // "This e-mail was sent from a contact form" footer.
    private static final Set<String> FIELD_TERMINATOR_LINES = new Set<String>{ '--' };
    // Invisible format characters (zero-width spaces/joiners, left-to-right marks, BOM, soft hyphen...)
    // that Outlook can insert around text; they would otherwise stop a label such as "Full Name" matching.
    private static final Pattern INVISIBLE_CHARS = Pattern.compile('[\\p{Cf}]');
    // Every Unicode space (non-breaking, narrow, ideographic...) plus tab, read as a plain space.
    private static final Pattern UNICODE_SPACES = Pattern.compile('[\\p{Zs}\\t]');
    // A website inquiry has at least Full Name and Email; fewer labels on a first read means the HTML
    // probably kept its line breaks as raw newlines (pre / white-space:pre text), so it is re-read.
    private static final Integer MIN_LABELS_EXPECTED = 2;

    private static final Pattern EMAIL_PATTERN =
        Pattern.compile('[A-Za-z0-9._%+\'\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}');
    // Matches http(s)://... or www.<domain>.<tld>... URLs. Trailing punctuation (. , ; : ) ] >) is trimmed afterwards.
    private static final Pattern URL_PATTERN =
        Pattern.compile('(?i)(https?://[^\\s<>"\'\\)\\]]+|www\\.[A-Za-z0-9\\-]+\\.[A-Za-z]{2,}[^\\s<>"\'\\)\\]]*)');
    // Microsoft Outlook SafeLinks wrapper: the real URL is in the url= query parameter.
    private static final Pattern SAFELINKS_URL_PATTERN =
        Pattern.compile('(?i)safelinks\\.protection\\.outlook\\.com/\\?.*?url=([^&]+)');
    @TestVisible
    private static final String NO_ACCESS_DUPLICATE_MESSAGE = 'A matching record exists that you don\'t have access to.';
    // Lower-case accented letters -> base letter; used only to sort option labels.
    private static final Map<String, String> ACCENT_FOLDS = new Map<String, String>{
        'å' => 'a', 'ä' => 'a', 'á' => 'a', 'à' => 'a', 'â' => 'a', 'ã' => 'a',
        'é' => 'e', 'è' => 'e', 'ê' => 'e', 'ë' => 'e',
        'í' => 'i', 'ì' => 'i', 'î' => 'i', 'ï' => 'i',
        'ó' => 'o', 'ò' => 'o', 'ô' => 'o', 'õ' => 'o', 'ö' => 'o', 'ø' => 'o',
        'ú' => 'u', 'ù' => 'u', 'û' => 'u', 'ü' => 'u',
        'ç' => 'c', 'ñ' => 'n', 'ý' => 'y'
    };
    private static final Pattern NUMERIC_ENTITY_PATTERN = Pattern.compile('&#(x?[0-9A-Fa-f]{1,6});');

    /** Test hook: when set, used instead of Website_Inquiry_Mapping__mdt.getAll(). */
    @TestVisible
    private static List<Website_Inquiry_Mapping__mdt> mappingOverride;

    // ==================================================================================
    // DTOs
    // ==================================================================================

    public class PicklistOption implements Comparable {
        @AuraEnabled public String label;
        @AuraEnabled public String value;

        public PicklistOption(String label, String value) {
            this.label = label;
            this.value = value;
        }

        public Integer compareTo(Object other) {
            return sortKey(this.label).compareTo(sortKey(((PicklistOption) other).label));
        }
    }

    /** Static form data for the LWC preview. */
    public class FormConfig {
        @AuraEnabled public List<PicklistOption> lobOptions;
        @AuraEnabled public List<PicklistOption> leadTypeOptions;
        @AuraEnabled public List<PicklistOption> countryOptions;
        @AuraEnabled public String defaultCountry;   // 'US' (USA) when it is a valid Country__c value
        @AuraEnabled public String defaultCurrency;  // UserInfo.getDefaultCurrency()
        @AuraEnabled public String leadSource;       // always LEAD_SOURCE_WEBSITE
    }

    /** Result of parsing one email. All values are suggestions the user can edit. */
    public class ParsedInquiry {
        @AuraEnabled public Boolean isWebsiteInquiry = false;
        @AuraEnabled public Boolean subjectMatched = false;
        @AuraEnabled public List<String> labelsFound = new List<String>();
        @AuraEnabled public String firstName;
        @AuraEnabled public String lastName;
        @AuraEnabled public String company;
        @AuraEnabled public String email;
        @AuraEnabled public String mobile;
        @AuraEnabled public String phone;
        @AuraEnabled public String lobRaw;       // "Interested In" text exactly as on the website
        @AuraEnabled public String lob;          // resolved active LOB__c API value, or null
        @AuraEnabled public String description;
        @AuraEnabled public String country;
        @AuraEnabled public String countryRaw;   // "Country" text from the email, before code resolution
        @AuraEnabled public String currencyIsoCode;
        @AuraEnabled public String leadSource;
        @AuraEnabled public String website;
        @AuraEnabled public String city;
        @AuraEnabled public String requiredQuantity;
        @AuraEnabled public String siteSource;   // PGP_First / Write_to_Us / PGP_Ceylon / null if subject did not match a scoped row
        // Lead fields the email actually filled (API names). The LWC uses this to hide inputs this
        // site doesn't send. Fields missing here mean the email carried no value for them.
        @AuraEnabled public List<String> targetsPresent = new List<String>();
    }

    /** Values the user confirmed in the preview (createLead's leadJson). */
    public class LeadInput {
        public String firstName;
        public String lastName;
        public String company;
        public String email;
        public String mobile;
        public String phone;
        public String lob;
        public String leadType;
        public String country;
        public String description;
        public String website;
        public String city;
        public String requiredQuantity;
        public String interestedIn;
        public String assignedUserId;
    }

    public class DuplicateInfo {
        @AuraEnabled public Id id;
        @AuraEnabled public String objectType; // Lead or Contact
        @AuraEnabled public String name;
        @AuraEnabled public String company;
        @AuraEnabled public String email;
        @AuraEnabled public String ownerName;
        @AuraEnabled public String url;
    }

    public class CreateLeadResult {
        @AuraEnabled public Boolean success = false;
        @AuraEnabled public Id leadId;
        @AuraEnabled public String leadUrl;
        @AuraEnabled public List<DuplicateInfo> duplicates = new List<DuplicateInfo>();
        // Matches the duplicate rule found that the user cannot see (not returned in duplicates).
        @AuraEnabled public Integer hiddenDuplicateCount = 0;
        // True when the insert was stopped by a duplicate rule (even if no match is visible).
        @AuraEnabled public Boolean duplicateDetected = false;
        // True when every firing duplicate rule allows the save (Allow + alert), so "Create Anyway" can succeed.
        @AuraEnabled public Boolean canCreateAnyway = false;
        // Owner after the assignment rule ran; null when the creator can no longer see the Lead.
        @AuraEnabled public String ownerName;
        // False when the creator lost access to the new Lead (Lead OWD Private + reassignment).
        @AuraEnabled public Boolean leadAccessible = false;
        @AuraEnabled public String errorMessage;
    }

    /** Active Website_Inquiry_Mapping__mdt rows, pre-indexed (built by loadMappingConfig). */
    public class MappingConfig {
        public List<String> subjectPhrases = new List<String>();               // lower-cased phrases
        // lower-cased subject phrase -> Website_Source__c of the row (null when the row has no site set).
        public Map<String, String> siteByPhrase = new Map<String, String>();
        public List<String> bodyPhrases = new List<String>();                  // lower-cased Body phrases (site in siteByPhrase)
        public Set<String> excludeLabels = new Set<String>();                  // normalized labels of Exclude rows
        public List<String> footerPhrases = new List<String>();                // lower-cased Footer phrases
        public Map<String, String> targetByLabel = new Map<String, String>();     // normalized label -> Lead field
        public Map<String, String> lobByWebsiteValue = new Map<String, String>(); // normalized website text -> LOB API value
        public Map<String, String> countryByWebsiteValue = new Map<String, String>(); // normalized country name -> ISO code
        // Normalized labels of Field rows that are inactive or target a non-whitelisted field: their
        // line (and its value lines) must not be read into the previous field.
        public Set<String> ignoredLabels = new Set<String>();
        // Every Field row label as written on the website (mapped and ignored), for bodies without line breaks.
        public List<String> labelTexts = new List<String>();
    }

    // ==================================================================================
    // Public API
    // ==================================================================================

    @AuraEnabled(cacheable=true)
    public static FormConfig getFormConfig() {
        try {
            FormConfig config = new FormConfig();
            config.lobOptions = activeOptions(Lead.LOB__c.getDescribe().getPicklistValues(), false);
            config.leadTypeOptions = activeOptions(Lead.Lead_Type__c.getDescribe().getPicklistValues(), false);
            config.countryOptions = activeOptions(Lead.Country__c.getDescribe().getPicklistValues(), true);
            config.defaultCountry = defaultCountry();
            config.defaultCurrency = UserInfo.getDefaultCurrency();
            config.leadSource = LEAD_SOURCE_WEBSITE;
            return config;
        } catch (Exception e) {
            throw auraError('Unable to load the Lead form: ' + e.getMessage());
        }
    }

    @AuraEnabled
    public static ParsedInquiry parseInquiry(String subject, String body) {
        try {
            return parse(subject, body, loadMappingConfig());
        } catch (Exception e) {
            throw auraError('Unable to read this email: ' + e.getMessage());
        }
    }

    /**
     * Creates the Lead from the values confirmed in the preview.
     * Business problems (missing/invalid values, validation rules, duplicates) come back in the
     * result (success = false) so the LWC can show them inline; only malformed input or
     * unexpected failures throw AuraHandledException.
     *
     * @param leadJson       serialized LeadInput
     * @param allowDuplicate false on the first Accept; true after the user chose "Create Anyway"
     */
    @AuraEnabled
    public static CreateLeadResult createLead(String leadJson, Boolean allowDuplicate) {
        LeadInput input;
        try {
            input = String.isBlank(leadJson) ? null : (LeadInput) JSON.deserialize(leadJson, LeadInput.class);
        } catch (JSONException e) {
            input = null;
        }
        if (input == null) {
            throw auraError('No Lead details were received. Please reload the email and try again.');
        }

        CreateLeadResult result = new CreateLeadResult();
        List<String> problems = validateInput(input);
        if (!problems.isEmpty()) {
            result.errorMessage = String.join(problems, ' ');
            return result;
        }

        Lead newLead = buildLead(input);
        Database.SaveResult saveResult;
        try {
            saveResult = Database.insert(newLead, buildDmlOptions(allowDuplicate == true), AccessLevel.USER_MODE);
        } catch (Exception e) {
            // User-mode CRUD/FLS violations (and any DML raised as an exception) land here.
            result.errorMessage = cleanErrorMessage(e.getMessage());
            return result;
        }

        if (saveResult.isSuccess()) {
            result.success = true;
            result.leadId = saveResult.getId();
            result.leadUrl = recordUrl('Lead', saveResult.getId());
            applyOwnerVisibility(result);
            return result;
        }

        Set<Id> duplicateIds = new Set<Id>();
        Boolean rulesAllowSave = true;
        List<String> messages = new List<String>();
        List<String> duplicateMessages = new List<String>();
        for (Database.Error err : saveResult.getErrors()) {
            if (err instanceof Database.DuplicateError) {
                result.duplicateDetected = true;
                Datacloud.DuplicateResult duplicateResult = ((Database.DuplicateError) err).getDuplicateResult();
                if (duplicateResult != null && !duplicateResult.isAllowSave()) {
                    rulesAllowSave = false;
                }
                duplicateIds.addAll(duplicateIdsFrom(duplicateResult));
                addUnique(duplicateMessages, err.getMessage());
            } else {
                addUnique(messages, err.getMessage());
            }
        }

        if (result.duplicateDetected) {
            // Still stopped although allowSave was already true = a blocking rule: never offer "Create Anyway" then.
            result.canCreateAnyway = rulesAllowSave && allowDuplicate != true;
            result.duplicates = describeDuplicates(duplicateIds);
            result.hiddenDuplicateCount = duplicateIds.size() - result.duplicates.size();
            if (!result.canCreateAnyway) {
                for (String message : duplicateMessages) {
                    addUnique(messages, message);
                }
            }
            if (result.duplicates.isEmpty()) {
                addUnique(messages, NO_ACCESS_DUPLICATE_MESSAGE);
            }
        }
        if (!messages.isEmpty()) {
            result.errorMessage = String.join(messages, ' ');
        }
        return result;
    }

    /**
     * Lead OWD is Private and the assignment rule may hand the new Lead to another user or queue,
     * so the creator may no longer see it. Reads the owner in user mode: no row (or no access)
     * means leadAccessible = false and ownerName = null.
     */
    @TestVisible
    private static void applyOwnerVisibility(CreateLeadResult result) {
        result.leadAccessible = false;
        result.ownerName = null;
        try {
            for (Lead created : [SELECT Id, Owner.Name FROM Lead WHERE Id = :result.leadId WITH USER_MODE LIMIT 1]) {
                result.leadAccessible = true;
                result.ownerName = created.Owner?.Name;
            }
        } catch (Exception e) {
            result.leadAccessible = false;
            result.ownerName = null;
        }
    }

    private static void addUnique(List<String> messages, String message) {
        if (String.isNotBlank(message) && !messages.contains(message)) {
            messages.add(message);
        }
    }

    // ==================================================================================
    // Configuration
    // ==================================================================================

    /** The single place Website_Inquiry_Mapping__mdt is read. Returns usable rows, active or not. */
    @TestVisible
    private static List<Website_Inquiry_Mapping__mdt> loadAllMappings() {
        List<Website_Inquiry_Mapping__mdt> source = mappingOverride != null
            ? mappingOverride
            : Website_Inquiry_Mapping__mdt.getAll().values();
        List<Website_Inquiry_Mapping__mdt> usable = new List<Website_Inquiry_Mapping__mdt>();
        for (Website_Inquiry_Mapping__mdt m : source) {
            if (String.isNotBlank(m.Source_Value__c) && String.isNotBlank(m.Mapping_Type__c)) {
                usable.add(m);
            }
        }
        return usable;
    }

    /** Active rows only. */
    @TestVisible
    private static List<Website_Inquiry_Mapping__mdt> loadMappings() {
        List<Website_Inquiry_Mapping__mdt> active = new List<Website_Inquiry_Mapping__mdt>();
        for (Website_Inquiry_Mapping__mdt m : loadAllMappings()) {
            if (m.Is_Active__c == true) {
                active.add(m);
            }
        }
        return active;
    }

    @TestVisible
    private static MappingConfig loadMappingConfig() {
        return loadMappingConfig(null);
    }

    /**
     * Builds the parsing config. When siteFilter is set, rows whose Website_Source__c is set and
     * does not match siteFilter are excluded (so a Field/LOB/Country row scoped to Site A does not
     * leak into Site B's parse). Subject rows are always included - they're how we detect the site.
     * Rows with a blank Website_Source__c apply to every site (that's how the original Site 1
     * Field/LOB rows keep working unchanged).
     */
    @TestVisible
    private static MappingConfig loadMappingConfig(String siteFilter) {
        MappingConfig config = new MappingConfig();
        Map<String, String> activeLobValues = activeLobValuesByKey();
        Set<String> activeLobApiValues = new Set<String>(activeLobValues.values());

        for (Website_Inquiry_Mapping__mdt m : loadAllMappings()) {
            String target = m.Target_Value__c == null ? null : m.Target_Value__c.trim();
            String rowSite = m.Website_Source__c;
            // Subject and Body rows are kept regardless of filter; everything else is scoped.
            if (m.Mapping_Type__c != MAPPING_TYPE_SUBJECT && m.Mapping_Type__c != MAPPING_TYPE_BODY
                    && siteFilter != null && String.isNotBlank(rowSite) && rowSite != siteFilter) {
                continue;
            }
            if (m.Mapping_Type__c == MAPPING_TYPE_FIELD) {
                if (String.isNotBlank(m.Source_Value__c)) {
                    config.labelTexts.add(normalizeSpaces(m.Source_Value__c));
                }
                String allowedTarget = canonicalTarget(target);
                if (m.Is_Active__c == true && allowedTarget != null) {
                    config.targetByLabel.put(normalizeLabel(m.Source_Value__c), allowedTarget);
                } else {
                    // A known website label we must not import: still recognised, so its value is skipped.
                    config.ignoredLabels.add(normalizeLabel(m.Source_Value__c));
                }
                continue;
            }
            if (m.Is_Active__c != true) {
                continue;
            }
            if (m.Mapping_Type__c == MAPPING_TYPE_SUBJECT) {
                String phrase = normalizeSpaces(m.Source_Value__c).toLowerCase();
                config.subjectPhrases.add(phrase);
                config.siteByPhrase.put(phrase, String.isBlank(rowSite) ? null : rowSite);
            } else if (m.Mapping_Type__c == MAPPING_TYPE_BODY) {
                String phrase = normalizeSpaces(m.Source_Value__c).toLowerCase();
                config.bodyPhrases.add(phrase);
                config.siteByPhrase.put(phrase, String.isBlank(rowSite) ? null : rowSite);
            } else if (m.Mapping_Type__c == MAPPING_TYPE_EXCLUDE) {
                // Recognised like an ignored label (its value is never imported), and its presence
                // means the email is not an inquiry.
                config.excludeLabels.add(normalizeLabel(m.Source_Value__c));
                config.ignoredLabels.add(normalizeLabel(m.Source_Value__c));
                config.labelTexts.add(normalizeSpaces(m.Source_Value__c));
            } else if (m.Mapping_Type__c == MAPPING_TYPE_FOOTER) {
                config.footerPhrases.add(normalizeSpaces(m.Source_Value__c).toLowerCase());
            } else if (m.Mapping_Type__c == MAPPING_TYPE_LOB) {
                // Ignore mappings pointing at a value that is not an active LOB (restricted picklist).
                if (target != null && activeLobApiValues.contains(target)) {
                    config.lobByWebsiteValue.put(normalizeLabel(m.Source_Value__c), target);
                }
            } else if (m.Mapping_Type__c == MAPPING_TYPE_COUNTRY) {
                if (String.isNotBlank(target)) {
                    config.countryByWebsiteValue.put(normalizeLabel(m.Source_Value__c), target);
                }
            }
        }
        // An active, whitelisted mapping wins over an inactive/ignored row for the same label.
        config.ignoredLabels.removeAll(config.targetByLabel.keySet());
        return config;
    }

    /** Case-insensitive whitelist check; returns the canonical API name or null. */
    private static String canonicalTarget(String target) {
        if (String.isBlank(target)) {
            return null;
        }
        for (String allowed : ALLOWED_TARGETS) {
            if (allowed.equalsIgnoreCase(target)) {
                return allowed;
            }
        }
        return null;
    }

    // ==================================================================================
    // Parsing
    // ==================================================================================

    @TestVisible
    private static ParsedInquiry parse(String subject, String body, MappingConfig config) {
        ParsedInquiry parsed = new ParsedInquiry();
        parsed.country = defaultCountry();
        parsed.currencyIsoCode = UserInfo.getDefaultCurrency();
        parsed.leadSource = LEAD_SOURCE_WEBSITE;

        String normalizedSubject = normalizeSpaces(subject).toLowerCase();
        for (String phrase : config.subjectPhrases) {
            if (String.isNotBlank(phrase) && normalizedSubject.contains(phrase)) {
                parsed.subjectMatched = true;
                parsed.siteSource = config.siteByPhrase.get(phrase);
                break;
            }
        }
        List<String> lines = toLines(body);
        // Some sites send a free-text subject ("<Name> - <Company>"): a Body phrase in the email then
        // identifies the form instead (subjectMatched then means "subject or body phrase matched").
        if (!parsed.subjectMatched) {
            String bodyPhrase = firstBodyPhrase(lines, config.bodyPhrases);
            if (bodyPhrase != null) {
                parsed.subjectMatched = true;
                parsed.siteSource = config.siteByPhrase.get(bodyPhrase);
            }
        }
        // Rebuild the config scoped to the detected site so same-label-different-mapping across sites
        // can coexist. Blank-scope rows (e.g. the original Site 1/2 rows) always apply.
        if (parsed.siteSource != null) {
            config = loadMappingConfig(parsed.siteSource);
        }

        Map<String, List<String>> valuesByTarget = extractValues(lines, config, parsed.labelsFound);
        if (parsed.labelsFound.size() < MIN_LABELS_EXPECTED && String.isNotBlank(body)
                && body.contains('\n') && looksLikeHtml(body)) {
            List<String> rawLines = toLines(body, true);
            List<String> rawLineLabels = new List<String>();
            Map<String, List<String>> rawLineValues = extractValues(rawLines, config, rawLineLabels);
            if (rawLineLabels.size() > parsed.labelsFound.size()) {
                lines = rawLines;
                valuesByTarget = rawLineValues;
                parsed.labelsFound.clear();
                parsed.labelsFound.addAll(rawLineLabels);
            }
        }
        // Outlook can pass a forwarded message with no line breaks at all ("From: X Sent: ...Subject:
        // ...Full NameMaria GomezCompany..."): re-read it split at the header names and labels.
        if ((parsed.labelsFound.size() < MIN_LABELS_EXPECTED || !valuesByTarget.containsKey(TARGET_NAME))
                && String.isNotBlank(body)) {
            List<String> splitLines = toLinesSplitAtLabels(body, config);
            List<String> splitLabels = new List<String>();
            Map<String, List<String>> splitValues = extractValues(splitLines, config, splitLabels);
            if (splitLabels.size() > parsed.labelsFound.size()) {
                lines = splitLines;
                valuesByTarget = splitValues;
                parsed.labelsFound.clear();
                parsed.labelsFound.addAll(splitLabels);
            }
        }
        // A forward whose subject was retyped still carries the original subject in its header block.
        if (!parsed.subjectMatched) {
            String headerSite = headerSubjectSiteMatch(lines, config);
            if (headerSite != null || headerSubjectMatches(lines, config.subjectPhrases)) {
                parsed.subjectMatched = true;
                if (headerSite != null && parsed.siteSource == null) {
                    parsed.siteSource = headerSite;
                    config = loadMappingConfig(headerSite);
                    // Re-extract with the scoped config in case the site has its own labels.
                    List<String> rerunLabels = new List<String>();
                    Map<String, List<String>> rerunValues = extractValues(lines, config, rerunLabels);
                    if (rerunLabels.size() >= parsed.labelsFound.size()) {
                        valuesByTarget = rerunValues;
                        parsed.labelsFound.clear();
                        parsed.labelsFound.addAll(rerunLabels);
                    }
                }
            }
        }

        // A form email carrying an Exclude label (e.g. "Job Role" on a job application) is never a Lead.
        if (hasLabel(lines, config.excludeLabels)) {
            return parsed;
        }
        parsed.isWebsiteInquiry = parsed.subjectMatched
            || (valuesByTarget.containsKey(TARGET_NAME) && valuesByTarget.containsKey(TARGET_EMAIL));
        if (!parsed.isWebsiteInquiry) {
            return parsed;
        }

        String fullName = joinValue(valuesByTarget.get(TARGET_NAME), ' ');
        List<String> nameParts = splitFullName(fullName);
        parsed.firstName = truncate(nameParts[0], MAX_FIRST_NAME);
        parsed.lastName = truncate(nameParts[1], MAX_LAST_NAME);
        // A one-word Full Name (e.g. "XianYong") stays in Last Name with First Name left empty.
        parsed.company = truncate(joinValue(valuesByTarget.get(TARGET_COMPANY), ' '), MAX_COMPANY);
        parsed.email = truncate(extractEmail(joinValue(valuesByTarget.get(TARGET_EMAIL), ' ')), MAX_EMAIL);
        parsed.mobile = truncate(cleanPhone(joinValue(valuesByTarget.get(TARGET_MOBILE), ' ')), MAX_PHONE);
        parsed.phone = truncate(cleanPhone(joinValue(valuesByTarget.get(TARGET_PHONE), ' ')), MAX_PHONE);
        parsed.lobRaw = joinValue(valuesByTarget.get(TARGET_LOB), ' ');
        parsed.lob = resolveLob(parsed.lobRaw, config);
        parsed.description = truncate(joinValue(valuesByTarget.get(TARGET_DESCRIPTION), '\n'), MAX_DESCRIPTION);
        parsed.website = truncate(resolveWebsite(joinValue(valuesByTarget.get(TARGET_WEBSITE), ' '), lines), MAX_WEBSITE);
        parsed.city = truncate(joinValue(valuesByTarget.get(TARGET_CITY), ' '), MAX_CITY);
        parsed.requiredQuantity = truncate(joinValue(valuesByTarget.get(TARGET_REQUIRED_QUANTITY), ' '), MAX_REQUIRED_QUANTITY);
        parsed.countryRaw = joinValue(valuesByTarget.get(TARGET_COUNTRY), ' ');
        String resolvedCountry = resolveCountry(parsed.countryRaw, config);
        if (resolvedCountry != null) {
            parsed.country = resolvedCountry;
        }
        parsed.targetsPresent = new List<String>(valuesByTarget.keySet());
        return parsed;
    }

    /**
     * Website "Country" text -> active Country__c API value: configured Country mapping first, then a
     * case-insensitive match on an active value's API name or label; otherwise null (user picks).
     */
    @TestVisible
    private static String resolveCountry(String rawValue, MappingConfig config) {
        if (String.isBlank(rawValue)) {
            return null;
        }
        String key = normalizeLabel(rawValue);
        if (config.countryByWebsiteValue.containsKey(key)) {
            String code = config.countryByWebsiteValue.get(key);
            if (activeValues(Lead.Country__c.getDescribe().getPicklistValues()).contains(code)) {
                return code;
            }
        }
        return activeCountryValuesByKey().get(key);
    }

    /** normalized API name / label -> API value, for active Country__c values only. */
    private static Map<String, String> activeCountryValuesByKey() {
        Map<String, String> byKey = new Map<String, String>();
        for (Schema.PicklistEntry pe : Lead.Country__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                byKey.put(normalizeLabel(pe.getValue()), pe.getValue());
                byKey.put(normalizeLabel(pe.getLabel()), pe.getValue());
            }
        }
        return byKey;
    }

    /** Returns the first Body phrase contained in a body line (case-insensitive), else null. */
    @TestVisible
    private static String firstBodyPhrase(List<String> lines, List<String> bodyPhrases) {
        if (bodyPhrases.isEmpty()) {
            return null;
        }
        for (String line : lines) {
            String lower = line.toLowerCase();
            for (String phrase : bodyPhrases) {
                if (String.isNotBlank(phrase) && lower.contains(phrase)) {
                    return phrase;
                }
            }
        }
        return null;
    }

    /** True when a line is one of the labels, standalone ("Job Role") or inline ("Job Role: x"). */
    @TestVisible
    private static Boolean hasLabel(List<String> lines, Set<String> labels) {
        if (labels.isEmpty()) {
            return false;
        }
        for (String line : lines) {
            Integer colon = line.indexOf(':');
            if (labels.contains(normalizeLabel(line))
                    || (colon > 0 && labels.contains(normalizeLabel(line.substring(0, colon))))) {
                return true;
            }
        }
        return false;
    }

    /** Returns the Website_Source__c of the first subject phrase that matches a header "Subject:" line, else null. */
    private static String headerSubjectSiteMatch(List<String> lines, MappingConfig config) {
        for (String line : lines) {
            String key = headerKey(line);
            if (!key.startsWith(HEADER_SUBJECT)) {
                continue;
            }
            for (String phrase : config.subjectPhrases) {
                if (String.isNotBlank(phrase) && key.contains(phrase)) {
                    return config.siteByPhrase.get(phrase);
                }
            }
        }
        return null;
    }

    /**
     * Walks the lines and collects the value lines of each configured label, keyed by Lead field.
     *  - A standalone label line (the website's table format) starts a field; its value is the
     *    following lines until the next label, a separator or the end.
     *  - "Label: value" on one line is also accepted, but a later standalone label for the same
     *    field replaces it (so a forwarder's signature such as "Email: me@x.com" above the
     *    forwarded inquiry cannot win over the inquiry's own Email row).
     *  - Otherwise the first occurrence of a field wins. Inside Description (free text) a line that
     *    repeats an already-captured label (e.g. "Company", "Email: me@x.com") is kept as message
     *    text; elsewhere a repeated label is ignored.
     *  - An ignored label (inactive or non-whitelisted Field row, MappingConfig.ignoredLabels) ends
     *    the current field, and its value lines are skipped until the next known label.
     *  - A forward/reply boundary (marker such as "Begin forwarded message" / "-----Original
     *    Message-----", an Outlook "From: / Sent: / Subject:" header block, or "On ... wrote:")
     *    starts a new section. The section with the most labels wins, ties going to the later one,
     *    so the forwarded original beats the forwarder's note and signature above it, and a
     *    quoted unrelated message below the inquiry cannot wipe it out.
     *  - A divider line (underscores) only ends the current field.
     */
    @TestVisible
    private static Map<String, List<String>> extractValues(List<String> lines, MappingConfig config, List<String> labelsFound) {
        Map<String, String> targetByLabel = config.targetByLabel;
        Set<String> ignoredLabels = config.ignoredLabels;
        Map<String, List<String>> valuesByTarget = new Map<String, List<String>>();
        Set<String> inlineTargets = new Set<String>(); // fields whose current value came from "Label: value"
        List<String> current = null; // value lines of the field being read; null = not inside a field
        String currentTarget = null;
        Map<String, List<String>> bestValues = null; // best earlier section (see forward boundaries)
        List<String> bestLabels = null;

        for (Integer i = 0; i < lines.size(); i++) {
            String line = lines[i];
            String normalized = normalizeLabel(line);

            if (isSectionBoundary(lines, i, normalized)) {
                if (bestLabels == null || labelsFound.size() >= bestLabels.size()) {
                    bestValues = valuesByTarget;
                    bestLabels = new List<String>(labelsFound);
                }
                valuesByTarget = new Map<String, List<String>>();
                inlineTargets.clear();
                labelsFound.clear();
                current = null;
                currentTarget = null;
                continue;
            }

            // Label match on the whole line ("Email") or on the part before the first colon ("Email: x").
            String target = null;
            String rawLabel = null;
            String inlineValue = null;
            Boolean standalone = false;
            Boolean ignored = false;
            if (targetByLabel.containsKey(normalized)) {
                target = targetByLabel.get(normalized);
                rawLabel = line;
                standalone = true;
            } else if (ignoredLabels.contains(normalized)) {
                ignored = true;
            } else {
                Integer colon = line.indexOf(':');
                if (colon > 0) {
                    String head = normalizeLabel(line.substring(0, colon));
                    if (targetByLabel.containsKey(head)) {
                        target = targetByLabel.get(head);
                        rawLabel = line.substring(0, colon);
                        inlineValue = line.substring(colon + 1).trim();
                    } else if (ignoredLabels.contains(head)) {
                        ignored = true;
                    }
                }
            }

            if (target != null) {
                Boolean repeated = valuesByTarget.containsKey(target) && !(standalone && inlineTargets.contains(target));
                if (repeated && current != null && currentTarget == TARGET_DESCRIPTION) {
                    current.add(line); // label text written inside the message - keep it as message text
                    continue;
                }
                current = startField(target, rawLabel, standalone, valuesByTarget, inlineTargets, labelsFound);
                currentTarget = current == null ? null : target;
                if (current != null && String.isNotBlank(inlineValue)) {
                    current.add(inlineValue);
                }
                continue;
            }

            if (ignored) {
                current = null;
                currentTarget = null;
                continue;
            }

            if (startsWithAny(normalized, FIELD_TERMINATORS) || FIELD_TERMINATOR_LINES.contains(normalized)) {
                current = null;
                currentTarget = null;
                continue;
            }

            if (current != null) {
                Integer footer = footerIndex(line, config.footerPhrases);
                if (footer >= 0) {
                    // "...Only u--This e-mail was sent..." -> "...Only u" (drop the "--" delimiter too).
                    String beforeFooter = line.substring(0, footer).trim().removeEnd('--').trim();
                    if (String.isNotBlank(beforeFooter)) {
                        current.add(beforeFooter);
                    }
                    current = null;
                    currentTarget = null;
                    continue;
                }
                current.add(line);
            }
        }
        if (bestLabels != null && bestLabels.size() > labelsFound.size()) {
            labelsFound.clear();
            labelsFound.addAll(bestLabels);
            return bestValues;
        }
        return valuesByTarget;
    }

    /** Position where the first Footer phrase starts in the line (case-insensitive), or -1. */
    @TestVisible
    private static Integer footerIndex(String line, List<String> footerPhrases) {
        Integer first = -1;
        String lower = line.toLowerCase();
        for (String phrase : footerPhrases) {
            Integer at = String.isBlank(phrase) ? -1 : lower.indexOf(phrase);
            if (at >= 0 && (first < 0 || at < first)) {
                first = at;
            }
        }
        return first;
    }

    /** True when line i starts a forwarded/quoted message: a forward marker, a header block or "On ... wrote:". */
    @TestVisible
    private static Boolean isSectionBoundary(List<String> lines, Integer index, String normalized) {
        if (startsWithAny(normalized, FORWARD_MARKERS)) {
            return true;
        }
        if (normalized.startsWith('on ') && normalized.endsWith(' wrote')) { // normalizeLabel drops the colon
            return true;
        }
        if (!headerKey(lines[index]).startsWith(HEADER_FROM)) {
            return false;
        }
        Boolean hasDate = false;
        Boolean hasSubject = false;
        Integer last = Math.min(lines.size() - 1, index + HEADER_BLOCK_LINES);
        for (Integer i = index + 1; i <= last; i++) {
            String key = headerKey(lines[i]);
            hasDate = hasDate || startsWithAny(key, HEADER_DATE);
            hasSubject = hasSubject || key.startsWith(HEADER_SUBJECT);
        }
        return hasDate && hasSubject;
    }

    /** True when a "Subject:" header line inside the body (a forwarded message) contains a subject phrase. */
    private static Boolean headerSubjectMatches(List<String> lines, List<String> subjectPhrases) {
        for (String line : lines) {
            String key = headerKey(line);
            if (!key.startsWith(HEADER_SUBJECT)) {
                continue;
            }
            for (String phrase : subjectPhrases) {
                if (String.isNotBlank(phrase) && key.contains(phrase)) {
                    return true;
                }
            }
        }
        return false;
    }

    /** Lower-case line without a plain-text bold "*" around the header name ("*From:* x" -> "from: x"). */
    private static String headerKey(String line) {
        return line.toLowerCase().removeStart('*').replace(':*', ':').trim();
    }

    /** Convenience overload: label -> Lead field map only, no ignored labels. */
    @TestVisible
    private static Map<String, List<String>> extractValues(List<String> lines, Map<String, String> targetByLabel, List<String> labelsFound) {
        MappingConfig config = new MappingConfig();
        config.targetByLabel = targetByLabel;
        return extractValues(lines, config, labelsFound);
    }

    /** Registers a field occurrence; returns the list to collect its value lines into, or null to ignore it. */
    private static List<String> startField(String target, String rawLabel, Boolean standalone,
            Map<String, List<String>> valuesByTarget, Set<String> inlineTargets, List<String> labelsFound) {
        if (valuesByTarget.containsKey(target) && !(standalone && inlineTargets.contains(target))) {
            return null; // repeated label - keep the first value
        }
        List<String> values = new List<String>();
        valuesByTarget.put(target, values);
        if (standalone) {
            inlineTargets.remove(target);
        } else {
            inlineTargets.add(target);
        }
        String label = rawLabel.trim().removeEnd(':').trim();
        if (!labelsFound.contains(label)) {
            labelsFound.add(label);
        }
        return values;
    }

    private static Boolean startsWithAny(String normalizedLine, List<String> prefixes) {
        for (String prefix : prefixes) {
            if (normalizedLine.startsWith(prefix)) {
                return true;
            }
        }
        return false;
    }

    /**
     * Converts an HTML or plain-text body into trimmed, non-empty text lines. HTML block tags
     * become line breaks, inline tags are dropped, style/script/head content and comments are
     * skipped, and entities are decoded. Uses indexOf scanning, not regex, for large bodies.
     */
    @TestVisible
    private static List<String> toLines(String body) {
        return toLines(body, false);
    }

    /**
     * keepRawNewlines = true reads raw newlines inside HTML as line breaks too (text in a pre or
     * white-space:pre block); by default HTML lines come from tags only.
     */
    @TestVisible
    private static List<String> toLines(String body, Boolean keepRawNewlines) {
        return linesFromText(toText(body, keepRawNewlines));
    }

    /**
     * For a body that arrives as run-together text: every header name and forward marker starts a
     * line (so header blocks still separate the forwarder's note from the inquiry), and within each
     * section the first occurrence of each label becomes its own line. Only the first occurrence is
     * split, so a label word inside a later value ("Sunrise Juice Company") stays in the value.
     */
    @TestVisible
    private static List<String> toLinesSplitAtLabels(String body, MappingConfig config) {
        String text = INVISIBLE_CHARS.matcher(toText(body, false)).replaceAll('');
        text = UNICODE_SPACES.matcher(text).replaceAll(' ');
        List<String> headerLines = linesFromText(HEADER_START_PATTERN.matcher(text).replaceAll('\n$1'));
        Pattern labelPattern = labelPattern(config.labelTexts);
        if (labelPattern == null) {
            return headerLines;
        }
        List<String> lines = new List<String>();
        List<String> section = new List<String>();
        for (Integer i = 0; i < headerLines.size(); i++) {
            if (isSectionBoundary(headerLines, i, normalizeLabel(headerLines[i]))) {
                lines.addAll(splitAtFirstLabels(String.join(section, '\n'), labelPattern));
                section.clear();
                lines.add(headerLines[i]);
            } else {
                section.add(headerLines[i]);
            }
        }
        lines.addAll(splitAtFirstLabels(String.join(section, '\n'), labelPattern));
        return lines;
    }

    /** Puts the first occurrence of each label (with an optional trailing colon) on its own line. */
    private static List<String> splitAtFirstLabels(String text, Pattern labelPattern) {
        List<String> parts = new List<String>();
        Set<String> seen = new Set<String>();
        Matcher m = labelPattern.matcher(text);
        Integer pos = 0;
        while (m.find()) {
            String key = normalizeLabel(m.group(1));
            if (seen.contains(key)) {
                continue;
            }
            seen.add(key);
            parts.add(text.substring(pos, m.start()));
            parts.add('\n' + m.group(1) + '\n');
            pos = m.end();
        }
        parts.add(text.substring(pos));
        return linesFromText(String.join(parts, ''));
    }

    /**
     * Case-sensitive alternation of the labels, longest first ("Email Address" before "Email");
     * "Message / Inquiry" also matches "Message/Inquiry". Null when there are no labels.
     */
    private static Pattern labelPattern(List<String> labelTexts) {
        List<String> byLength = new List<String>();
        for (String label : labelTexts) {
            Integer at = 0;
            while (at < byLength.size() && byLength[at].length() >= label.length()) {
                at++;
            }
            if (at == byLength.size()) {
                byLength.add(label);
            } else {
                byLength.add(at, label);
            }
        }
        List<String> alternatives = new List<String>();
        for (String label : byLength) {
            List<String> pieces = new List<String>();
            for (String piece : label.split('/')) {
                List<String> words = new List<String>();
                for (String word : piece.trim().split(' ')) {
                    if (String.isNotBlank(word)) {
                        words.add(Pattern.quote(word));
                    }
                }
                pieces.add(String.join(words, ' +'));
            }
            alternatives.add(String.join(pieces, ' */ *'));
        }
        return alternatives.isEmpty() ? null : Pattern.compile('(' + String.join(alternatives, '|') + ') *:?');
    }

    /** HTML or plain-text body -> decoded text with "\n" line breaks; null -> ''. */
    private static String toText(String body, Boolean keepRawNewlines) {
        if (String.isBlank(body)) {
            return '';
        }
        String text = body.replace('\r\n', '\n').replace('\r', '\n');
        if (looksLikeHtml(text)) {
            text = stripHtml(text, keepRawNewlines);
        }
        return decodeEntities(text);
    }

    /** Text -> trimmed, non-empty, space-normalized lines without "> " quote prefixes. */
    private static List<String> linesFromText(String text) {
        List<String> lines = new List<String>();
        if (String.isBlank(text)) {
            return lines;
        }
        for (String raw : text.split('\n')) {
            String line = stripQuotePrefix(normalizeSpaces(tabToInlineSeparator(raw)));
            if (String.isNotBlank(line)) {
                lines.add(line);
            }
        }
        return lines;
    }

    private static Boolean looksLikeHtml(String text) {
        String lower = text.toLowerCase();
        for (String marker : new List<String>{ '<html', '<body', '<table', '<td', '<div', '<p>', '<p ', '<br', '<span' }) {
            if (lower.contains(marker)) {
                return true;
            }
        }
        return false;
    }

    private static String stripHtml(String html, Boolean keepRawNewlines) {
        // In HTML, raw newlines are normally just whitespace - visual lines come from tags.
        String text = keepRawNewlines ? html : html.replace('\n', ' ');
        List<String> parts = new List<String>();
        Integer pos = 0;
        Integer len = text.length();

        while (pos < len) {
            Integer lt = text.indexOf('<', pos);
            if (lt < 0) {
                parts.add(text.substring(pos));
                break;
            }
            if (lt > pos) {
                parts.add(text.substring(pos, lt));
            }

            if (text.substring(lt, Math.min(lt + 4, len)) == '<!--') {
                Integer endComment = text.indexOf('-->', lt + 4);
                pos = endComment < 0 ? len : endComment + 3;
                continue;
            }

            Integer gt = text.indexOf('>', lt + 1);
            if (gt < 0) {
                parts.add(text.substring(lt)); // stray "<" in text
                break;
            }

            String tagName = tagName(text.substring(lt + 1, gt));
            if (SKIPPED_CONTENT_TAGS.contains(tagName) && !text.substring(lt + 1, gt).trim().startsWith('/')) {
                Integer closeTag = text.indexOfIgnoreCase('</' + tagName, gt + 1);
                Integer closeEnd = closeTag < 0 ? -1 : text.indexOf('>', closeTag);
                pos = closeEnd < 0 ? len : closeEnd + 1;
                continue;
            }
            if (LINE_BREAK_TAGS.contains(tagName)) {
                parts.add('\n');
            }
            pos = gt + 1;
        }
        return String.join(parts, '');
    }

    /**
     * "Label<\t>value" (a two-column table copied as text) -> "Label: value", so it is read like an
     * inline label. A leading tab (indentation) or a label already ending in ":" is left alone.
     */
    @TestVisible
    private static String tabToInlineSeparator(String raw) {
        Integer tab = raw.indexOf('\t');
        if (tab <= 0 || String.isBlank(raw.substring(0, tab))) {
            return raw;
        }
        String head = raw.substring(0, tab).trim();
        String tail = raw.substring(tab).trim();
        if (String.isBlank(tail) || head.endsWith(':')) {
            return raw;
        }
        return head + ': ' + tail;
    }

    /** "> > Full Name" (a plain-text forward/reply quoting the original) -> "Full Name". */
    private static String stripQuotePrefix(String line) {
        String result = line;
        while (result.startsWith('>')) {
            result = result.substring(1).trim();
        }
        return result;
    }

    /** "td class=x" -> "td", "/tr" -> "tr", "br/" -> "br". */
    private static String tagName(String tagContent) {
        String content = tagContent.trim().removeStart('/').trim().toLowerCase();
        Integer endIdx = 0;
        while (endIdx < content.length()) {
            String ch = content.substring(endIdx, endIdx + 1);
            if (ch == ' ' || ch == '/' || ch == '\t') {
                break;
            }
            endIdx++;
        }
        return content.substring(0, endIdx);
    }

    @TestVisible
    private static String decodeEntities(String text) {
        if (text == null || !text.contains('&')) {
            return text;
        }
        String decoded = text
            .replace('&nbsp;', ' ')
            .replace('&lt;', '<')
            .replace('&gt;', '>')
            .replace('&quot;', '"')
            .replace('&#39;', '\'')
            .replace('&apos;', '\'')
            .replace('&copy;', '©');

        if (decoded.contains('&#')) {
            Matcher m = NUMERIC_ENTITY_PATTERN.matcher(decoded);
            List<String> parts = new List<String>();
            Integer last = 0;
            while (m.find()) {
                parts.add(decoded.substring(last, m.start()));
                String code = m.group(1);
                Integer codePoint = code.startsWithIgnoreCase('x')
                    ? hexToInt(code.substring(1))
                    : (code.isNumeric() ? Integer.valueOf(code) : null);
                parts.add(codePoint == null || codePoint <= 0 || codePoint > 1114111
                    ? m.group(0)
                    : String.fromCharArray(new List<Integer>{ codePoint }));
                last = m.end();
            }
            parts.add(decoded.substring(last));
            decoded = String.join(parts, '');
        }
        return decoded.replace('&amp;', '&'); // last, so "&amp;lt;" stays "&lt;"
    }

    private static Integer hexToInt(String hex) {
        String digits = '0123456789abcdef';
        Integer value = 0;
        for (Integer i = 0; i < hex.length(); i++) {
            Integer digit = digits.indexOf(hex.substring(i, i + 1).toLowerCase());
            if (digit < 0) {
                return null;
            }
            value = value * 16 + digit;
        }
        return value;
    }

    // ==================================================================================
    // Value helpers
    // ==================================================================================

    /** Returns [firstName, lastName]; last whitespace token = last name, single token = last name only. */
    @TestVisible
    private static List<String> splitFullName(String fullName) {
        String name = normalizeSpaces(fullName);
        if (String.isBlank(name)) {
            return new List<String>{ null, null };
        }
        Integer lastSpace = name.lastIndexOf(' ');
        if (lastSpace < 0) {
            return new List<String>{ null, name };
        }
        return new List<String>{ name.substring(0, lastSpace).trim(), name.substring(lastSpace + 1).trim() };
    }

    /** Returns the first e-mail address in the value (drops "mailto:" / "<mailto:...>" artefacts), else the cleaned text. */
    @TestVisible
    private static String extractEmail(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        String cleaned = value.replace('mailto:', ' ').replace('MAILTO:', ' ');
        Matcher m = EMAIL_PATTERN.matcher(cleaned);
        if (m.find()) {
            return m.group(0);
        }
        return normalizeSpaces(cleaned);
    }

    /**
     * Returns a URL for Lead.Website. Priority:
     *  1. If the "Company Website" value itself is a URL -> use it (safelinks unwrapped).
     *  2. Else scan the already-parsed body lines (Message Body, etc.) for the first URL -> use that.
     *  3. Else null, so the LWC input stays empty and the user can type one.
     * Plain-text values like "UV JOINT STOCK COMPANY" are dropped from Lead.Website; the LWC still
     * shows the parsed form so the user can edit if needed.
     */
    @TestVisible
    private static String resolveWebsite(String rawValue, List<String> bodyLines) {
        String fromValue = extractUrl(rawValue);
        if (String.isNotBlank(fromValue)) {
            return fromValue;
        }
        if (bodyLines == null) {
            return null;
        }
        for (String line : bodyLines) {
            String fromLine = extractUrl(line);
            if (String.isNotBlank(fromLine)) {
                return fromLine;
            }
        }
        return null;
    }

    /** Returns the first URL in the text (safelinks unwrapped), or null. Trailing punctuation is trimmed. */
    @TestVisible
    private static String extractUrl(String text) {
        if (String.isBlank(text)) {
            return null;
        }
        Matcher m = URL_PATTERN.matcher(text);
        if (!m.find()) {
            return null;
        }
        String url = m.group(0);
        // Trim trailing punctuation left in the capture (sentence end etc.).
        while (url.length() > 0 && '.,;:)]>!?'.contains(url.substring(url.length() - 1))) {
            url = url.substring(0, url.length() - 1);
        }
        return unwrapSafelinks(url);
    }

    /** If url is a Microsoft SafeLinks wrapper, URL-decode and return the real target URL; otherwise return url as is. */
    @TestVisible
    private static String unwrapSafelinks(String url) {
        if (String.isBlank(url)) {
            return url;
        }
        Matcher m = SAFELINKS_URL_PATTERN.matcher(url);
        if (!m.find()) {
            return url;
        }
        try {
            return EncodingUtil.urlDecode(m.group(1), 'UTF-8');
        } catch (Exception e) {
            return url;
        }
    }

    private static String cleanPhone(String value) {
        if (String.isBlank(value)) {
            return null;
        }
        return normalizeSpaces(value.replace('tel:', ' ').replace('TEL:', ' '));
    }

    /**
     * Website "Interested In" text -> active LOB__c API value: configured LOB mapping first, then a
     * case-insensitive match on an active value's API name or label; otherwise null (user picks).
     */
    @TestVisible
    private static String resolveLob(String rawValue, MappingConfig config) {
        if (String.isBlank(rawValue)) {
            return null;
        }
        String key = normalizeLabel(rawValue);
        if (config.lobByWebsiteValue.containsKey(key)) {
            return config.lobByWebsiteValue.get(key);
        }
        return activeLobValuesByKey().get(key);
    }

    /** normalized API name / label -> API value, for active LOB__c values only. */
    private static Map<String, String> activeLobValuesByKey() {
        Map<String, String> byKey = new Map<String, String>();
        for (Schema.PicklistEntry pe : Lead.LOB__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) {
                byKey.put(normalizeLabel(pe.getValue()), pe.getValue());
                byKey.put(normalizeLabel(pe.getLabel()), pe.getValue());
            }
        }
        return byKey;
    }

    /** Lower-case, single-spaced, without surrounding "*" (plain-text bold) or a trailing colon. */
    @TestVisible
    private static String normalizeLabel(String value) {
        String normalized = normalizeSpaces(value).toLowerCase();
        normalized = normalized.removeStart('*').removeEnd('*').trim();
        normalized = normalized.removeEnd(':').trim();
        normalized = normalized.removeEnd('*').trim();
        return normalized.replace(' /', '/').replace('/ ', '/'); // "Message / Inquiry" == "Message/Inquiry"
    }

    /** Case- and accent-insensitive sort key (so "Åland Islands" sorts under A). */
    @TestVisible
    private static String sortKey(String value) {
        String key = value == null ? '' : value.toLowerCase();
        for (String accented : ACCENT_FOLDS.keySet()) {
            if (key.contains(accented)) {
                key = key.replace(accented, ACCENT_FOLDS.get(accented));
            }
        }
        return key;
    }

    /** Collapses whitespace (incl. non-breaking / zero-width characters) and trims; null -> ''. */
    private static String normalizeSpaces(String value) {
        if (value == null) {
            return '';
        }
        String cleaned = INVISIBLE_CHARS.matcher(value).replaceAll('');
        cleaned = UNICODE_SPACES.matcher(cleaned).replaceAll(' ');
        return cleaned.normalizeSpace();
    }

    private static String joinValue(List<String> values, String separator) {
        if (values == null || values.isEmpty()) {
            return null;
        }
        String joined = String.join(values, separator).trim();
        return String.isBlank(joined) ? null : joined;
    }

    private static String truncate(String value, Integer maxLength) {
        if (value == null) {
            return null;
        }
        String trimmed = value.trim();
        if (String.isBlank(trimmed)) {
            return null;
        }
        return trimmed.left(maxLength);
    }

    // ==================================================================================
    // Lead creation
    // ==================================================================================

    @TestVisible
    private static List<String> validateInput(LeadInput input) {
        List<String> problems = new List<String>();
        List<String> missing = new List<String>();
        if (String.isBlank(input.lastName)) {
            missing.add('Last Name');
        }
        if (String.isBlank(input.lob)) {
            missing.add('Line of Business');
        }
        if (String.isBlank(input.leadType)) {
            missing.add('Lead Type');
        }
        if (!missing.isEmpty()) {
            problems.add('Please complete the required fields: ' + String.join(missing, ', ') + '.');
        }

        if (String.isNotBlank(input.lob) && !activeValues(Lead.LOB__c.getDescribe().getPicklistValues()).contains(input.lob)) {
            problems.add('Line of Business "' + input.lob + '" is not a valid value.');
        }
        if (String.isNotBlank(input.leadType) && !activeValues(Lead.Lead_Type__c.getDescribe().getPicklistValues()).contains(input.leadType)) {
            problems.add('Lead Type "' + input.leadType + '" is not a valid value.');
        }
        if (String.isNotBlank(input.country) && !activeValues(Lead.Country__c.getDescribe().getPicklistValues()).contains(input.country)) {
            problems.add('Country "' + input.country + '" is not a valid value.');
        }
        if (String.isNotBlank(input.email) && !EMAIL_PATTERN.matcher(input.email.trim()).matches()) {
            problems.add('Email "' + input.email.trim() + '" is not a valid email address.');
        }
        return problems;
    }

    @TestVisible
    private static Lead buildLead(LeadInput input) {
        Lead newLead = new Lead();
        newLead.FirstName = truncate(input.firstName, MAX_FIRST_NAME);
        newLead.LastName = truncate(input.lastName, MAX_LAST_NAME);
        // Company is optional on the form (individual buyers); Lead.Company is required by the platform,
        // so a blank value gets the same placeholder Salesforce Web-to-Lead uses.
        String company = truncate(input.company, MAX_COMPANY);
        newLead.Company = company == null ? COMPANY_NOT_PROVIDED : company;
        newLead.Email = truncate(input.email, MAX_EMAIL);
        newLead.MobilePhone = truncate(input.mobile, MAX_PHONE);
        newLead.Phone = truncate(input.phone, MAX_PHONE);
        newLead.Description = truncate(input.description, MAX_DESCRIPTION);
        newLead.LOB__c = input.lob;
        newLead.Lead_Type__c = input.leadType;
        newLead.Country__c = String.isBlank(input.country) ? null : input.country;
        newLead.Website = truncate(input.website, MAX_WEBSITE);
        newLead.City = truncate(input.city, MAX_CITY);
        newLead.Required_Quantity__c = truncate(input.requiredQuantity, MAX_REQUIRED_QUANTITY);
        newLead.Interested_In__c = truncate(input.interestedIn, MAX_INTERESTED_IN);
        newLead.OwnerId = String.isNotBlank(input.assignedUserId) ? (Id) input.assignedUserId : UserInfo.getUserId();
        newLead.LeadSource = LEAD_SOURCE_WEBSITE;
        newLead.CurrencyIsoCode = UserInfo.getDefaultCurrency();
        // Status is intentionally not set - Lead_Before_Save applies the defaults.
        return newLead;
    }

    /**
     * Partial-success insert (errors come back in the SaveResult), default assignment rule,
     * and duplicate rules evaluated as the running user. allowSave is only true after the user
     * explicitly confirmed "Create Anyway" - the org's Lead duplicate rule (Allow + alert)
     * otherwise blocks API saves of a matching record.
     */
    @TestVisible
    private static Database.DMLOptions buildDmlOptions(Boolean allowDuplicate) {
        Database.DMLOptions options = new Database.DMLOptions();
        options.optAllOrNone = false;
        options.assignmentRuleHeader.useDefaultRule = false;
        options.duplicateRuleHeader.allowSave = allowDuplicate == true;
        options.duplicateRuleHeader.runAsCurrentUser = true;
        return options;
    }

    private static Set<Id> duplicateIdsFrom(Datacloud.DuplicateResult duplicateResult) {
        Set<Id> ids = new Set<Id>();
        if (duplicateResult == null) {
            return ids;
        }
        for (Datacloud.MatchResult matchResult : duplicateResult.getMatchResults()) {
            for (Datacloud.MatchRecord matchRecord : matchResult.getMatchRecords()) {
                if (matchRecord.getRecord() != null && matchRecord.getRecord().Id != null) {
                    ids.add(matchRecord.getRecord().Id);
                }
            }
        }
        return ids;
    }

    /** Lead/Contact details for the given ids, limited to what the running user can see. */
    @TestVisible
    private static List<DuplicateInfo> describeDuplicates(Set<Id> recordIds) {
        List<DuplicateInfo> duplicates = new List<DuplicateInfo>();
        Set<Id> leadIds = new Set<Id>();
        Set<Id> contactIds = new Set<Id>();
        for (Id recordId : recordIds) {
            if (recordId.getSObjectType() == Lead.SObjectType) {
                leadIds.add(recordId);
            } else if (recordId.getSObjectType() == Contact.SObjectType) {
                contactIds.add(recordId);
            }
        }

        if (!leadIds.isEmpty()) {
            try {
                for (Lead l : [SELECT Id, Name, Company, Email, Owner.Name FROM Lead WHERE Id IN :leadIds WITH USER_MODE]) {
                    duplicates.add(duplicateInfo(l.Id, 'Lead', l.Name, l.Company, l.Email, l.Owner?.Name));
                }
            } catch (Exception e) {
                // No access to these fields - the matches are reported via hiddenDuplicateCount.
                System.debug(LoggingLevel.WARN, 'WebsiteInquiryLeadController: duplicate Lead lookup failed: ' + e.getMessage());
            }
        }
        if (!contactIds.isEmpty()) {
            try {
                for (Contact c : [SELECT Id, Name, Account.Name, Email, Owner.Name FROM Contact WHERE Id IN :contactIds WITH USER_MODE]) {
                    duplicates.add(duplicateInfo(c.Id, 'Contact', c.Name, c.Account?.Name, c.Email, c.Owner?.Name));
                }
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, 'WebsiteInquiryLeadController: duplicate Contact lookup failed: ' + e.getMessage());
            }
        }
        return duplicates;
    }

    private static DuplicateInfo duplicateInfo(Id recordId, String objectType, String name, String company, String email, String ownerName) {
        DuplicateInfo info = new DuplicateInfo();
        info.id = recordId;
        info.objectType = objectType;
        info.name = name;
        info.company = company;
        info.email = email;
        info.ownerName = ownerName;
        info.url = recordUrl(objectType, recordId);
        return info;
    }

    // ==================================================================================
    // Shared helpers
    // ==================================================================================

    /** Country used when the email gives none: always USA, if US is an active Lead Country__c value. */
    @TestVisible private static final String DEFAULT_COUNTRY = 'US';

    @TestVisible
    private static String defaultCountry() {
        return activeValues(Lead.Country__c.getDescribe().getPicklistValues()).contains(DEFAULT_COUNTRY) ? DEFAULT_COUNTRY : null;
    }

    private static List<PicklistOption> activeOptions(List<Schema.PicklistEntry> entries, Boolean sortByLabel) {
        List<PicklistOption> options = new List<PicklistOption>();
        for (Schema.PicklistEntry pe : entries) {
            if (pe.isActive()) {
                options.add(new PicklistOption(pe.getLabel(), pe.getValue()));
            }
        }
        if (sortByLabel) {
            options.sort();
        }
        return options;
    }

    private static Set<String> activeValues(List<Schema.PicklistEntry> entries) {
        Set<String> values = new Set<String>();
        for (Schema.PicklistEntry pe : entries) {
            if (pe.isActive()) {
                values.add(pe.getValue());
            }
        }
        return values;
    }

    private static String recordUrl(String objectApiName, Id recordId) {
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/r/' + objectApiName + '/' + recordId + '/view';
    }

    /** Strips the "FIELD_CUSTOM_VALIDATION_EXCEPTION, ...: []" wrapper from DML exception text. */
    @TestVisible
    private static String cleanErrorMessage(String message) {
        if (String.isBlank(message)) {
            return 'The Lead could not be created.';
        }
        String cleaned = message;
        Integer marker = cleaned.indexOf('_EXCEPTION, ');
        if (marker >= 0) {
            cleaned = cleaned.substring(marker + '_EXCEPTION, '.length());
        }
        cleaned = cleaned.removeEnd(': []').trim();
        return cleaned;
    }

    private static AuraHandledException auraError(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}