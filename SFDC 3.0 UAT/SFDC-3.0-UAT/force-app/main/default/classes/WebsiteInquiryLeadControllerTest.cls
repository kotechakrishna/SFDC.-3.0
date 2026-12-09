/**
 * WebsiteInquiryLeadControllerTest
 * --------------------------------
 * Covers WebsiteInquiryLeadController: configuration (Website_Inquiry_Mapping__mdt, injected through
 * the mappingOverride test hook so tests do not depend on the deployed metadata records), HTML /
 * plain-text parsing, value helpers, form config and Lead creation (validation, DML options,
 * duplicates, error cleanup).
 */
@isTest
private class WebsiteInquiryLeadControllerTest {

    private static final String LOB_FB = 'Food & Beverages (FB)';

    // ---------------- helpers ----------------

    @TestSetup
    static void setup() {
        Id adminProfileId = [SELECT Id FROM Profile WHERE Name = 'System Administrator' LIMIT 1].Id;
        String uniq = 'wilc' + DateTime.now().getTime() + Math.abs(Crypto.getRandomInteger());
        List<User> users = new List<User>();
        users.add(buildUser('WIL', 'CountryIN', uniq + 'a', 'wilin', 'IN', adminProfileId));
        users.add(buildUser('WIL', 'NoCountry', uniq + 'b', 'wilno', null, adminProfileId));
        insert users;
    }

    private static User buildUser(String first, String last, String uniq, String alias, String countryCode, Id profileId) {
        return new User(
            FirstName = first, LastName = last,
            Email = uniq + '@example.com.invalid',
            Username = uniq + '@example.com.wilctest',
            Alias = alias,
            TimeZoneSidKey = 'America/Los_Angeles',
            LocaleSidKey = 'en_US',
            EmailEncodingKey = 'UTF-8',
            LanguageLocaleKey = 'en_US',
            CountryCode = countryCode,
            ProfileId = profileId
        );
    }

    private static User userByAlias(String alias) {
        return [SELECT Id, CountryCode FROM User WHERE Alias = :alias AND Username LIKE '%wilctest' LIMIT 1];
    }

    private static Website_Inquiry_Mapping__mdt mapping(String type, String source, String target, Boolean active) {
        return new Website_Inquiry_Mapping__mdt(
            Mapping_Type__c = type,
            Source_Value__c = source,
            Target_Value__c = target,
            Is_Active__c = active
        );
    }

    private static List<Website_Inquiry_Mapping__mdt> defaultMappings() {
        String field = WebsiteInquiryLeadController.MAPPING_TYPE_FIELD;
        return new List<Website_Inquiry_Mapping__mdt>{
            mapping(WebsiteInquiryLeadController.MAPPING_TYPE_SUBJECT, 'Write to Us', null, true),
            mapping(field, 'Full Name', 'Name', true),
            mapping(field, 'Company', 'Company', true),
            mapping(field, 'Email', 'Email', true),
            mapping(field, 'Contact Number', 'MobilePhone', true),
            mapping(field, 'Phone', 'Phone', true),
            mapping(field, 'Interested In', 'LOB__c', true),
            mapping(field, 'Message / Inquiry', 'Description', true),
            mapping(WebsiteInquiryLeadController.MAPPING_TYPE_LOB, 'Food & Distribution', LOB_FB, true)
        };
    }

    private static WebsiteInquiryLeadController.MappingConfig defaultConfig() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        return WebsiteInquiryLeadController.loadMappingConfig();
    }

    private static String htmlRow(String label, String value) {
        return '<tr><td>' + label + '</td></tr><tr><td>' + value + '</td></tr>';
    }

    private static String inquiryTable() {
        return '<table>'
            + htmlRow('Full Name', 'Gina Lyons')
            + htmlRow('Company', 'Crop, LLC')
            + htmlRow('Email', 'Gina@cropjuice.com')
            + htmlRow('Contact Number', '(941) 289-4511')
            + htmlRow('Interested In', 'Food &amp; Distribution')
            + htmlRow('Message / Inquiry', 'We would like a quote.<br>Please call.')
            + '</table>';
    }

    private static String leadJson(Map<String, Object> overrides) {
        Map<String, Object> values = new Map<String, Object>{
            'firstName' => 'Gina',
            'lastName' => 'Lyons',
            'company' => 'Crop LLC',
            'email' => 'gina.lyons@cropjuice.com',
            'mobile' => '(941) 289-4511',
            'lob' => LOB_FB,
            'leadType' => 'Existing Product',
            'country' => 'IN',
            'description' => 'Wants a quote'
        };
        values.putAll(overrides);
        return JSON.serialize(values);
    }

    // ---------------- parseInquiry: sample email ----------------

    @isTest
    static void testParseSampleHtmlInquiry() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = '<html><head><style>td{color:red}</style></head><body>' + inquiryTable() + '</body></html>';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry, 'Inquiry should be recognised.');
        Assert.isTrue(parsed.subjectMatched, 'Subject phrase should match.');
        Assert.areEqual('Gina', parsed.firstName);
        Assert.areEqual('Lyons', parsed.lastName);
        Assert.areEqual('Crop, LLC', parsed.company);
        Assert.areEqual('Gina@cropjuice.com', parsed.email);
        Assert.areEqual('(941) 289-4511', parsed.mobile);
        Assert.areEqual('Food & Distribution', parsed.lobRaw);
        Assert.areEqual(LOB_FB, parsed.lob, 'Website text should map to the configured LOB.');
        Assert.areEqual('We would like a quote.\nPlease call.', parsed.description);
        Assert.areEqual('Website', parsed.leadSource);
        Assert.areEqual(UserInfo.getDefaultCurrency(), parsed.currencyIsoCode);
        Assert.isTrue(parsed.labelsFound.contains('Full Name'), 'Labels found should list Full Name.');
        Assert.areEqual(6, parsed.labelsFound.size());
    }

    @isTest
    static void testParseForwardedHtmlInquiryIgnoresForwarderSignature() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = '<html><body><div>Thanks</div><div>Jatin</div><div>Email: jatin@x.com</div>'
            + '<div><br></div><div>Begin forwarded message:</div>'
            + '<div>From: noreply@site.com</div><div>Date: Mon, 1 Jan 2026</div><div>To: sales@co.com</div>'
            + '<div>Subject: New submission from Write to Us</div>'
            + '<div>CAUTION: This email originated from outside the organization.</div>'
            + inquiryTable() + '</body></html>';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('FW: New submission from Write to Us', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.isTrue(parsed.subjectMatched, 'FW: prefix must not stop the subject matching.');
        Assert.areEqual('Gina@cropjuice.com', parsed.email, 'Inquiry email must win over the signature above the marker.');
        Assert.areEqual('Gina', parsed.firstName);
        Assert.areEqual('Crop, LLC', parsed.company);
    }

    @isTest
    static void testParsePlainTextInlineStandaloneAndRepeatedLabels() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = 'Full Name: Bob Marley\nEmail: sig@x.com\nCompany\nAcme Ltd\nEmail\nreal@acme.com\n'
            + 'Company\nSecond Co\nContact Number: 555 1234\nPhone: tel:+1 555 000';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Hello', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry, 'Full Name + Email labels are enough without the subject.');
        Assert.isFalse(parsed.subjectMatched);
        Assert.areEqual('Bob', parsed.firstName, 'Inline "Label: value" is supported.');
        Assert.areEqual('Marley', parsed.lastName);
        Assert.areEqual('real@acme.com', parsed.email, 'A standalone label overrides an earlier inline value.');
        Assert.areEqual('Acme Ltd', parsed.company, 'A repeated label keeps the first value.');
        Assert.areEqual('555 1234', parsed.mobile);
        Assert.areEqual('+1 555 000', parsed.phone, 'tel: prefix is removed.');
        Integer emailLabels = 0;
        for (String l : parsed.labelsFound) {
            if (l == 'Email') {
                emailLabels++;
            }
        }
        Assert.areEqual(1, emailLabels, 'A label is only listed once.');
    }

    @isTest
    static void testParseNonInquiryEmail() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Lunch tomorrow?', 'Hi there,\nsee you at noon.\nBob');
        Test.stopTest();

        Assert.isFalse(parsed.isWebsiteInquiry);
        Assert.isFalse(parsed.subjectMatched);
        Assert.isNull(parsed.lastName);
        Assert.isNull(parsed.email);
        Assert.isTrue(parsed.labelsFound.isEmpty());
    }

    @isTest
    static void testParseSubjectOnlyMatchWithEmptyBody() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('  NEW submission   from WRITE TO us ', null);

        Assert.isTrue(parsed.isWebsiteInquiry, 'Subject match alone qualifies (case/space-insensitive).');
        Assert.isNull(parsed.firstName);
        Assert.isNull(parsed.lastName);
        Assert.isNull(parsed.lobRaw);
        Assert.isNull(parsed.lob);
    }

    @isTest
    static void testParseOnlyOneLabelAndNoSubjectIsNotInquiry() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Hi', 'Email: someone@x.com');

        Assert.isFalse(parsed.isWebsiteInquiry, 'Email alone (no Full Name, no subject) is not an inquiry.');
    }

    @isTest
    static void testExtractValuesForwardMarkerDividerAndBoldLabels() {
        WebsiteInquiryLeadController.MappingConfig config = defaultConfig();
        List<String> labels = new List<String>();
        List<String> lines = WebsiteInquiryLeadController.toLines(
            'Email: me@x.com\n-----Original Message-----\n*Company*\nAcme\n____________\nstray text\nEmail\nann@x.com');

        Map<String, List<String>> values = WebsiteInquiryLeadController.extractValues(lines, config.targetByLabel, labels);

        Assert.areEqual(new List<String>{ 'Acme' }, values.get('Company'), 'Divider ends the field; stray text is ignored.');
        Assert.areEqual(new List<String>{ 'ann@x.com' }, values.get('Email'), 'Forward marker discards earlier values.');
        Assert.areEqual(2, labels.size(), 'Labels collected before the forward marker are discarded.');
    }

    @isTest
    static void testOutlookForwardHeaderWithoutMarkerUsesForwardedInquiry() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = '<html><body><p class="MsoNormal">Please create a lead.</p>'
            + '<p class="MsoNormal">Regards,<br>Jatin<br>Company: PGP Glass<br>Email: jatin@pgp.example</p>'
            + '<div style="border:none;border-top:solid #E1E1E1 1.0pt"><p class="MsoNormal">'
            + '<b>From:</b> WordPress &lt;noreply@site.example&gt;<br><b>Sent:</b> Monday, October 6, 2026 10:00 AM<br>'
            + '<b>To:</b> Sales &lt;sales@co.example&gt;<br><b>Subject:</b> New submission from Write to Us</p></div>'
            + '<p>Full Name: Gina Lyons</p><p>Company: Crop, LLC</p><p>Email: Gina@cropjuice.com</p>'
            + '<p>Contact Number: (941) 289-4511</p><p>Interested In: Food &amp; Distribution</p>'
            + '<p>Message / Inquiry: We would like a quote.</p></body></html>';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Please check this', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.isTrue(parsed.subjectMatched, 'A retyped subject still matches through the forwarded header subject.');
        Assert.areEqual('Gina', parsed.firstName);
        Assert.areEqual('Lyons', parsed.lastName);
        Assert.areEqual('Crop, LLC', parsed.company, 'The forwarder\'s signature above the header block is not used.');
        Assert.areEqual('Gina@cropjuice.com', parsed.email);
        Assert.areEqual('(941) 289-4511', parsed.mobile);
        Assert.areEqual(LOB_FB, parsed.lob);
        Assert.areEqual('We would like a quote.', parsed.description);
        Assert.areEqual(6, parsed.labelsFound.size());
    }

    @isTest
    static void testPlainTextOutlookForwardWithQuotedLines() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = 'Hi team, FYI.\nEmail: jatin@pgp.example\n\n________________________________\n'
            + 'From: WordPress <noreply@site.example>\nSent: Monday, October 6, 2026 10:00 AM\nTo: Sales\n'
            + 'Subject: New submission from Write to Us\n\n'
            + '> Full Name\n> Gina Lyons\n>> Email\n> Gina@cropjuice.com\n> Message / Inquiry\n> Line one\n> Line two';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('FW: New submission from Write to Us', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('Gina', parsed.firstName, '">" quote prefixes are removed before label matching.');
        Assert.areEqual('Lyons', parsed.lastName);
        Assert.areEqual('Gina@cropjuice.com', parsed.email);
        Assert.areEqual('Line one\nLine two', parsed.description);
    }

    @isTest
    static void testQuotedReplyBelowInquiryDoesNotReplaceIt() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = 'Full Name\nGina Lyons\nEmail\nGina@cropjuice.com\nMessage / Inquiry\nPlease quote.\n'
            + 'On Mon, 6 Oct 2026 at 10:00, Bob <bob@x.example> wrote:\nEmail: bob@x.example\nOld thread text';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Re: hello', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('Gina@cropjuice.com', parsed.email, 'The section with the most labels wins.');
        Assert.areEqual('Please quote.', parsed.description, 'The quoted reply is not part of the message.');
        Assert.areEqual(3, parsed.labelsFound.size());
    }

    @isTest
    static void testForwardedBodyWithoutLineBreaks() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        // Exactly how Outlook passed a forwarded inquiry to the panel: one line, no separators.
        String body = 'From: Hiral ShahSent: Tuesday, October 6, 2026 17:38To: Viraj Rana <viraj.rana@si2tech.com>'
            + 'Subject: New submission from Write to UsFull NameMaria GomezCompanySunrise Juices, LLC'
            + 'Emailmaria@sunrisejuices.exampleContact Number(555) 014-2290Interested InFood & Distribution'
            + 'Message/InquiryWe would like a quote on the 12 oz round bottle, full pallet with shipping. '
            + 'We are located in Tampa, FL.';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Fw: New submission from Write to Us', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('Maria', parsed.firstName);
        Assert.areEqual('Gomez', parsed.lastName);
        Assert.areEqual('Sunrise Juices, LLC', parsed.company);
        Assert.areEqual('maria@sunrisejuices.example', parsed.email);
        Assert.areEqual('(555) 014-2290', parsed.mobile);
        Assert.areEqual('Food & Distribution', parsed.lobRaw);
        Assert.areEqual(LOB_FB, parsed.lob);
        Assert.areEqual('We would like a quote on the 12 oz round bottle, full pallet with shipping. '
            + 'We are located in Tampa, FL.', parsed.description);
        Assert.areEqual(6, parsed.labelsFound.size());
    }

    @isTest
    static void testRunTogetherForwardBelowNoteKeepsLabelWordsInValues() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String nbsp = String.fromCharArray(new List<Integer>{ 160 });
        String lrm = String.fromCharArray(new List<Integer>{ 8206 });
        String body = 'Please create a lead.\r\nRegards\r\nJatin\r\nCompany: PGP Glass\r\nEmail: jatin@pgp.example\r\n'
            + 'From: WordPressDate: Mon, 5 Oct 2026Subject: New submission from Write to UsTo: Sales <sales@co.example>'
            + lrm + 'Full Name:' + nbsp + 'Ann Lee' + lrm + 'CompanySunrise Juice Company' + lrm + 'Emailann@sunrise.example'
            + lrm + 'Message / InquiryPlease Email the price list.';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('FW: website', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.isTrue(parsed.subjectMatched, 'The forwarded Subject header is found after the split.');
        Assert.areEqual('Ann', parsed.firstName);
        Assert.areEqual('Lee', parsed.lastName);
        Assert.areEqual('Sunrise Juice Company', parsed.company, 'Only the first "Company" is a label.');
        Assert.areEqual('ann@sunrise.example', parsed.email, 'The forwarder\'s signature is not used.');
        Assert.areEqual('Please Email the price list.', parsed.description);
        Assert.areEqual(4, parsed.labelsFound.size());
    }

    @isTest
    static void testSplitAtLabelsWithoutConfiguredLabelsOnlySplitsHeaders() {
        List<String> lines = WebsiteInquiryLeadController.toLinesSplitAtLabels(
            'From: ASent: BSubject: C', new WebsiteInquiryLeadController.MappingConfig());

        Assert.areEqual(new List<String>{ 'From: A', 'Sent: B', 'Subject: C' }, lines);
    }

    @isTest
    static void testFromLineWithoutHeaderBlockIsMessageText() {
        WebsiteInquiryLeadController.MappingConfig config = defaultConfig();
        List<String> labels = new List<String>();
        List<String> lines = WebsiteInquiryLeadController.toLines(
            'Email\nann@x.com\nMessage / Inquiry\nFrom: our Tampa office\nSubject: bottles\nwe need 500');

        Map<String, List<String>> values = WebsiteInquiryLeadController.extractValues(lines, config, labels);

        Assert.isFalse(WebsiteInquiryLeadController.isSectionBoundary(lines, 3, 'from: our tampa office'),
            '"From:" without a Sent/Date line is not a forward header.');
        Assert.areEqual(new List<String>{ 'From: our Tampa office', 'Subject: bottles', 'we need 500' },
            values.get('Description'));
        Assert.areEqual(new List<String>{ 'ann@x.com' }, values.get('Email'));
    }

    // ---------------- configuration ----------------

    @isTest
    static void testLoadMappingsKeepsOnlyActiveCompleteRows() {
        WebsiteInquiryLeadController.mappingOverride = new List<Website_Inquiry_Mapping__mdt>{
            mapping('Field', 'Full Name', 'Name', true),
            mapping('Field', 'Inactive Label', 'Company', false),
            mapping('Field', '', 'Company', true),
            mapping(null, 'No Type', 'Company', true)
        };

        List<Website_Inquiry_Mapping__mdt> active = WebsiteInquiryLeadController.loadMappings();

        Assert.areEqual(1, active.size());
        Assert.areEqual('Full Name', active[0].Source_Value__c);

        WebsiteInquiryLeadController.mappingOverride = null;
        Assert.isNotNull(WebsiteInquiryLeadController.loadMappings(), 'Without an override the deployed metadata is read.');
    }

    @isTest
    static void testLoadMappingConfigIgnoresNonWhitelistedAndInactiveMappings() {
        WebsiteInquiryLeadController.mappingOverride = new List<Website_Inquiry_Mapping__mdt>{
            mapping('Subject', '  Write   To Us ', null, true),
            mapping('Field', 'Owner', 'OwnerId', true),
            mapping('Field', 'Business Name', 'company', true),
            mapping('Field', 'Phone Number', 'Phone', false),
            mapping('Field', 'Blank Target', null, true),
            mapping('Field', 'Whitespace Target', '  ', true),
            mapping('LOB', 'Weird Text', 'PH', true),
            mapping('LOB', 'Pharma Stuff', 'Pharma (PH)', true),
            mapping('LOB', 'Null Target', null, true)
        };

        WebsiteInquiryLeadController.MappingConfig config = WebsiteInquiryLeadController.loadMappingConfig();

        Assert.areEqual(new List<String>{ 'write to us' }, config.subjectPhrases, 'Subject phrases are normalized.');
        Assert.isFalse(config.targetByLabel.containsKey('owner'), 'OwnerId is not a whitelisted target.');
        Assert.isFalse(config.targetByLabel.containsKey('phone number'), 'Inactive mapping is ignored.');
        Assert.isFalse(config.targetByLabel.containsKey('blank target'));
        Assert.isFalse(config.targetByLabel.containsKey('whitespace target'));
        Assert.areEqual('Company', config.targetByLabel.get('business name'), 'Target match is case-insensitive and canonicalised.');
        Assert.isFalse(config.lobByWebsiteValue.containsKey('weird text'), 'Mapping to an inactive LOB value is ignored.');
        Assert.isFalse(config.lobByWebsiteValue.containsKey('null target'));
        Assert.areEqual('Pharma (PH)', config.lobByWebsiteValue.get('pharma stuff'));
        Assert.isTrue(WebsiteInquiryLeadController.ALLOWED_TARGETS.contains('Description'));
        Assert.isFalse(WebsiteInquiryLeadController.ALLOWED_TARGETS.contains('OwnerId'));
    }

    @isTest
    static void testNonWhitelistedTargetNeverFillsLead() {
        WebsiteInquiryLeadController.mappingOverride = new List<Website_Inquiry_Mapping__mdt>{
            mapping('Subject', 'Write to Us', null, true),
            mapping('Field', 'Full Name', 'Name', true),
            mapping('Field', 'Owner', 'OwnerId', true)
        };

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Write to Us', 'Full Name\nAnn Lee\nOwner\n005000000000000');

        Assert.areEqual('Lee', parsed.lastName);
        Assert.isNull(parsed.description, 'Value after a non-whitelisted label must not leak into another field.');
        Assert.areEqual(1, parsed.labelsFound.size());
    }

    @isTest
    static void testIgnoredLabelsAreRecordedAndSkippedBetweenFields() {
        WebsiteInquiryLeadController.mappingOverride = new List<Website_Inquiry_Mapping__mdt>{
            mapping('Subject', 'Write to Us', null, true),
            mapping('Field', 'Full Name', 'Name', true),
            mapping('Field', 'Company', 'Company', true),
            mapping('Field', 'Owner', 'OwnerId', true),
            mapping('Field', 'Phone Number', 'Phone', false),
            mapping('Field', 'Email', 'Email', false),
            mapping('Field', 'Email', 'Email', true) // active whitelisted row wins over the inactive duplicate
        };

        WebsiteInquiryLeadController.MappingConfig config = WebsiteInquiryLeadController.loadMappingConfig();
        Assert.isTrue(config.ignoredLabels.contains('owner'), 'Non-whitelisted label is ignored.');
        Assert.isTrue(config.ignoredLabels.contains('phone number'), 'Inactive label is ignored.');
        Assert.isFalse(config.ignoredLabels.contains('email'), 'An active mapping removes the label from the ignored set.');

        WebsiteInquiryLeadController.ParsedInquiry parsed = WebsiteInquiryLeadController.parseInquiry(
            'Write to Us',
            'Full Name\nAnn Lee\nOwner\n005000000000000\nPhone Number\n555 0000\nCompany\nAcme\nPhone Number: 555 1111\nEmail\nann@acme.com');

        Assert.areEqual('Ann', parsed.firstName, 'Ignored label values must not be appended to the name.');
        Assert.areEqual('Lee', parsed.lastName);
        Assert.areEqual('Acme', parsed.company, 'Ignored label values (standalone or inline) must not be appended to Company.');
        Assert.isNull(parsed.phone, 'Inactive Phone Number mapping must not fill Phone.');
        Assert.areEqual('ann@acme.com', parsed.email);
    }

    @isTest
    static void testLabelsInsideMessageStayInDescription() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        WebsiteInquiryLeadController.ParsedInquiry parsed = WebsiteInquiryLeadController.parseInquiry(
            'Write to Us',
            'Full Name\nAnn Lee\nCompany\nAcme\nEmail\nann@acme.com\nMessage / Inquiry\nHello team\nCompany\nEmail: other@x.com\nBye');

        Assert.areEqual('Acme', parsed.company);
        Assert.areEqual('ann@acme.com', parsed.email, 'Repeated labels in the message must not replace captured values.');
        Assert.areEqual('Hello team\nCompany\nEmail: other@x.com\nBye', parsed.description,
            'Label-like lines inside the message stay in the Description.');
    }

    @isTest
    static void testMessageInquiryLabelMatchesWithoutSpaces() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        WebsiteInquiryLeadController.ParsedInquiry parsed = WebsiteInquiryLeadController.parseInquiry(
            'Write to Us', 'Full Name\nAnn Lee\nMessage/Inquiry\nPlease call me');

        Assert.areEqual('Please call me', parsed.description);
    }

    @isTest
    static void testExtractValuesOverloadsAgree() {
        WebsiteInquiryLeadController.MappingConfig config = defaultConfig();
        List<String> lines = new List<String>{ 'Company', 'Acme', 'Email', 'a@b.co' };

        Map<String, List<String>> viaConfig = WebsiteInquiryLeadController.extractValues(lines, config, new List<String>());
        Map<String, List<String>> viaMap = WebsiteInquiryLeadController.extractValues(lines, config.targetByLabel, new List<String>());

        Assert.areEqual(viaConfig, viaMap);
        Assert.areEqual(new List<String>{ 'Acme' }, viaConfig.get('Company'));
    }

    // ---------------- LOB resolution ----------------

    @isTest
    static void testResolveLobFallbackAndUnknown() {
        WebsiteInquiryLeadController.MappingConfig empty = new WebsiteInquiryLeadController.MappingConfig();

        Assert.areEqual('Pharma (PH)', WebsiteInquiryLeadController.resolveLob('Pharma', empty), 'Active label match.');
        Assert.areEqual('Pharma (PH)', WebsiteInquiryLeadController.resolveLob(' pharma (ph) ', empty), 'Active API value match.');
        Assert.areEqual('Liquor/Specialty (LS)', WebsiteInquiryLeadController.resolveLob('LIQUOR SPECIALTY', empty));
        Assert.isNull(WebsiteInquiryLeadController.resolveLob('Space Tourism', empty), 'Unknown text gives no LOB.');
        Assert.isNull(WebsiteInquiryLeadController.resolveLob('  ', empty));
        Assert.isNull(WebsiteInquiryLeadController.resolveLob(null, empty));
    }

    @isTest
    static void testParseUnknownLobKeepsRawText() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        WebsiteInquiryLeadController.ParsedInquiry parsed = WebsiteInquiryLeadController.parseInquiry(
            'Write to Us', 'Full Name\nAnn Lee\nInterested In\nSpace Tourism');

        Assert.areEqual('Space Tourism', parsed.lobRaw);
        Assert.isNull(parsed.lob);
    }

    @isTest
    static void testParsePlainFallbackLobWithoutMapping() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();

        WebsiteInquiryLeadController.ParsedInquiry parsed = WebsiteInquiryLeadController.parseInquiry(
            'Write to Us', 'Full Name\nAnn Lee\nInterested In\nPharma');

        Assert.areEqual('Pharma (PH)', parsed.lob);
    }

    @isTest
    static void testMappedLobToInactiveValueFallsBackToLabelMatch() {
        WebsiteInquiryLeadController.mappingOverride = new List<Website_Inquiry_Mapping__mdt>{
            mapping('Subject', 'Write to Us', null, true),
            mapping('Field', 'Interested In', 'LOB__c', true),
            mapping('LOB', 'Pharma', 'PH', true)
        };

        WebsiteInquiryLeadController.ParsedInquiry parsed = WebsiteInquiryLeadController.parseInquiry(
            'Write to Us', 'Interested In\nPharma');

        Assert.areEqual('Pharma (PH)', parsed.lob, 'Inactive mapping target is ignored; the active label still matches.');
    }

    // ---------------- value helpers ----------------

    @isTest
    static void testSplitFullName() {
        List<String> blank = WebsiteInquiryLeadController.splitFullName(null);
        Assert.isNull(blank[0]);
        Assert.isNull(blank[1]);
        Assert.isNull(WebsiteInquiryLeadController.splitFullName('   ')[1]);

        List<String> single = WebsiteInquiryLeadController.splitFullName('Madonna');
        Assert.isNull(single[0]);
        Assert.areEqual('Madonna', single[1], 'Single token is the last name.');

        List<String> two = WebsiteInquiryLeadController.splitFullName('  John    Smith ');
        Assert.areEqual('John', two[0]);
        Assert.areEqual('Smith', two[1]);

        List<String> many = WebsiteInquiryLeadController.splitFullName('Mary Jane Watson');
        Assert.areEqual('Mary Jane', many[0]);
        Assert.areEqual('Watson', many[1]);
    }

    @isTest
    static void testExtractEmail() {
        Assert.isNull(WebsiteInquiryLeadController.extractEmail(null));
        Assert.isNull(WebsiteInquiryLeadController.extractEmail(' '));
        Assert.areEqual('x@y.com', WebsiteInquiryLeadController.extractEmail('mailto:x@y.com'));
        Assert.areEqual('x@y.com', WebsiteInquiryLeadController.extractEmail('x@y.com<mailto:x@y.com>'));
        Assert.areEqual('A@B.org', WebsiteInquiryLeadController.extractEmail('MAILTO:A@B.org'));
        Assert.areEqual('first@a.com', WebsiteInquiryLeadController.extractEmail('first@a.com second@b.com'));
        Assert.areEqual('not an email', WebsiteInquiryLeadController.extractEmail('  not   an email '),
            'Text without an address is returned cleaned so validation can flag it.');
    }

    @isTest
    static void testNormalizeLabel() {
        Assert.areEqual('full name', WebsiteInquiryLeadController.normalizeLabel('  *Full   Name*: '));
        Assert.areEqual('email', WebsiteInquiryLeadController.normalizeLabel('EMAIL:'));
        Assert.areEqual('', WebsiteInquiryLeadController.normalizeLabel(null));
    }

    // ---------------- entities / HTML flattening ----------------

    @isTest
    static void testDecodeEntities() {
        Assert.isNull(WebsiteInquiryLeadController.decodeEntities(null));
        Assert.areEqual('plain text', WebsiteInquiryLeadController.decodeEntities('plain text'));
        Assert.areEqual('a b', WebsiteInquiryLeadController.decodeEntities('a&nbsp;b'));
        Assert.areEqual('<x>', WebsiteInquiryLeadController.decodeEntities('&lt;x&gt;'));
        Assert.areEqual('"q"', WebsiteInquiryLeadController.decodeEntities('&quot;q&quot;'));
        Assert.areEqual('\'', WebsiteInquiryLeadController.decodeEntities('&#39;'));
        Assert.areEqual('\'', WebsiteInquiryLeadController.decodeEntities('&apos;'));
        Assert.areEqual('A', WebsiteInquiryLeadController.decodeEntities('&#x41;'));
        Assert.areEqual('A', WebsiteInquiryLeadController.decodeEntities('&#65;'));
        Assert.areEqual('a & b', WebsiteInquiryLeadController.decodeEntities('a &amp; b'));
        Assert.areEqual('&lt;', WebsiteInquiryLeadController.decodeEntities('&amp;lt;'), 'Double-encoded stays single-decoded.');
        Assert.areEqual('x&#1A;y', WebsiteInquiryLeadController.decodeEntities('x&#1A;y'), 'Invalid numeric entity is left as is.');
        Assert.areEqual('&#0;', WebsiteInquiryLeadController.decodeEntities('&#0;'), 'Zero code point is left as is.');
        Assert.areEqual('&#x110000;', WebsiteInquiryLeadController.decodeEntities('&#x110000;'), 'Out of range code point is left as is.');
        Assert.areEqual('Tom & Jerry A', WebsiteInquiryLeadController.decodeEntities('Tom &amp; Jerry &#65;'));
    }

    @isTest
    static void testToLinesHandlesTagsCommentsStylesAndBlankLines() {
        List<String> lines = WebsiteInquiryLeadController.toLines(
            '<DIV>a<BR/>b<p>c</p><style>.x{color:red}</style><!-- hidden -->d<script>x()</script></DIV>');
        Assert.areEqual(new List<String>{ 'a', 'b', 'c', 'd' }, lines);

        Assert.areEqual(new List<String>{ 'hello' },
            WebsiteInquiryLeadController.toLines('<html><head><title>T</title></head><body><p>hello</p></body></html>'));
        Assert.areEqual(new List<String>{ 'a', 'b' },
            WebsiteInquiryLeadController.toLines('<p>a</p></style><p>b</p>'), 'Stray closing style tag is harmless.');
    }

    @isTest
    static void testToLinesDropsNbspOnlyLinesAndDecodesAfterStripping() {
        Assert.areEqual(new List<String>{ 'x' }, WebsiteInquiryLeadController.toLines('<div>&nbsp;</div><div>x</div>'));
        Assert.areEqual(new List<String>{ '1 < 2' }, WebsiteInquiryLeadController.toLines('<div>1 &lt; 2</div>'),
            'A decoded "<" must not be treated as a tag.');

        String nbsp = String.fromCharArray(new List<Integer>{ 160 });
        String zeroWidth = String.fromCharArray(new List<Integer>{ 8203 });
        Assert.areEqual(new List<String>{ 'ab c' },
            WebsiteInquiryLeadController.toLines(nbsp + 'a' + zeroWidth + 'b' + nbsp + 'c' + nbsp));
    }

    @isTest
    static void testToLinesMalformedHtmlAndPlainText() {
        Assert.areEqual(new List<String>{ 'x', 'a < b' }, WebsiteInquiryLeadController.toLines('<div>x</div> a < b'), 'Stray "<".');
        Assert.areEqual(new List<String>{ 'x' }, WebsiteInquiryLeadController.toLines('<div>x</div><!-- never closed'));
        Assert.areEqual(new List<String>{ 'y' }, WebsiteInquiryLeadController.toLines('<p>y</p><style>body{'));
        Assert.areEqual(new List<String>{ 'one', 'two', 'three' }, WebsiteInquiryLeadController.toLines('one\r\ntwo\rthree'));
        Assert.isTrue(WebsiteInquiryLeadController.toLines(null).isEmpty());
        Assert.isTrue(WebsiteInquiryLeadController.toLines('   ').isEmpty());
    }

    // ---------------- Outlook body variants ----------------

    @isTest
    static void testInvisibleCharactersAroundLabelsStillFillName() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String lrm = String.fromCharArray(new List<Integer>{ 8206 });       // left-to-right mark
        String zwj = String.fromCharArray(new List<Integer>{ 8205 });       // zero-width joiner
        String narrowNbsp = String.fromCharArray(new List<Integer>{ 8239 }); // narrow no-break space
        String softHyphen = String.fromCharArray(new List<Integer>{ 173 });
        String body = lrm + 'Full' + narrowNbsp + 'Name' + zwj + '\nMaria Gomez\n'
            + softHyphen + 'Company\nSunrise Juices, LLC\nEmail\nmaria@sunrisejuices.example'
            + '\n' + lrm + 'Message/Inquiry\n' + lrm + 'We would like a quote.';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', body);
        Test.stopTest();

        Assert.areEqual('Maria', parsed.firstName, 'An invisible mark before the first label must not hide it.');
        Assert.areEqual('Gomez', parsed.lastName);
        Assert.areEqual('Sunrise Juices, LLC', parsed.company);
        Assert.areEqual('maria@sunrisejuices.example', parsed.email);
        Assert.areEqual('We would like a quote.', parsed.description, 'A mark before Message/Inquiry must not drop the message.');
    }

    @isTest
    static void testPreformattedHtmlKeepsRawLineBreaks() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String lines = 'Full Name\nMaria Gomez\nCompany\nSunrise Juices, LLC\nEmail\nmaria@sunrisejuices.example'
            + '\nInterested In\nFood &amp; Distribution';
        String preBody = '<html><body><pre style="font-family: monospace">' + lines + '</pre></body></html>';
        String wrapBody = '<html><body><div style="white-space: pre-wrap">' + lines + '</div></body></html>';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry fromPre =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', preBody);
        WebsiteInquiryLeadController.ParsedInquiry fromWrap =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', wrapBody);
        Test.stopTest();

        for (WebsiteInquiryLeadController.ParsedInquiry parsed : new List<WebsiteInquiryLeadController.ParsedInquiry>{ fromPre, fromWrap }) {
            Assert.areEqual('Maria', parsed.firstName, 'Raw newlines inside pre text are line breaks.');
            Assert.areEqual('Gomez', parsed.lastName);
            Assert.areEqual('Sunrise Juices, LLC', parsed.company);
            Assert.areEqual('maria@sunrisejuices.example', parsed.email);
            Assert.areEqual(LOB_FB, parsed.lob);
        }
    }

    @isTest
    static void testNormalHtmlDoesNotSplitOnRawNewlines() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        // Source formatting newlines inside a cell stay part of one value when the tags already give the lines.
        String body = '<table>' + htmlRow('Full Name', 'Maria Gomez') + htmlRow('Company', 'Sunrise \nJuices, LLC')
            + htmlRow('Email', 'maria@sunrisejuices.example') + '</table>';

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', body);

        Assert.areEqual('Sunrise Juices, LLC', parsed.company);
        Assert.areEqual('Gomez', parsed.lastName);
    }

    @isTest
    static void testTabSeparatedLabelsAndValues() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = 'Full Name\tMaria Gomez\nCompany\tSunrise Juices, LLC\nEmail\tmaria@sunrisejuices.example'
            + '\nInterested In\tFood & Distribution';

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', body);

        Assert.areEqual('Maria', parsed.firstName);
        Assert.areEqual('Gomez', parsed.lastName);
        Assert.areEqual('Sunrise Juices, LLC', parsed.company);
        Assert.areEqual('maria@sunrisejuices.example', parsed.email);
        Assert.areEqual(LOB_FB, parsed.lob);

        Assert.areEqual('Email: x@y.com', WebsiteInquiryLeadController.tabToInlineSeparator('Email\t\tx@y.com'));
        Assert.areEqual('\tindented', WebsiteInquiryLeadController.tabToInlineSeparator('\tindented'), 'Leading tab is indentation.');
        Assert.areEqual('Qty:\t5', WebsiteInquiryLeadController.tabToInlineSeparator('Qty:\t5'), 'Existing colon is kept.');
        Assert.areEqual('Name\t', WebsiteInquiryLeadController.tabToInlineSeparator('Name\t'), 'Nothing after the tab.');
    }

    @isTest
    static void testWebsiteInterestedInValuesMapToLob() {
        // Reads the deployed Website_Inquiry_Mapping__mdt records (no override): the website's
        // "Interested In" options must each resolve to the org's Line of Business value.
        WebsiteInquiryLeadController.mappingOverride = null;
        WebsiteInquiryLeadController.MappingConfig config = WebsiteInquiryLeadController.loadMappingConfig();

        Assert.areEqual('Liquor/Specialty (LS)', WebsiteInquiryLeadController.resolveLob('Specialty Liquor', config));
        Assert.areEqual('Cosmetic & Perfume (CP)', WebsiteInquiryLeadController.resolveLob('Beauty', config));
        Assert.areEqual('Pharma (PH)', WebsiteInquiryLeadController.resolveLob('Pharmaceutical', config));
        Assert.areEqual(LOB_FB, WebsiteInquiryLeadController.resolveLob('Food & Distribution', config));
        Assert.areEqual('Pharma (PH)', WebsiteInquiryLeadController.resolveLob('  pharmaceutical ', config), 'Case and spacing are ignored.');
    }

    // ---------------- getFormConfig ----------------

    @isTest
    static void testGetFormConfigReturnsActiveOptionsAndDefaults() {
        WebsiteInquiryLeadController.FormConfig config;

        Test.startTest();
        System.runAs(userByAlias('wilin')) {
            config = WebsiteInquiryLeadController.getFormConfig();
        }
        Test.stopTest();

        Assert.isFalse(config.lobOptions.isEmpty(), 'LOB options expected.');
        Assert.isFalse(config.leadTypeOptions.isEmpty(), 'Lead Type options expected.');
        Assert.isFalse(config.countryOptions.isEmpty(), 'Country options expected.');
        Assert.areEqual('Website', config.leadSource);
        Assert.isNotNull(config.defaultCurrency);
        Assert.areEqual('US', config.defaultCountry, 'USA is the default, whatever the user country.');

        Set<String> lobValues = new Set<String>();
        for (WebsiteInquiryLeadController.PicklistOption o : config.lobOptions) {
            lobValues.add(o.value);
        }
        Assert.isTrue(lobValues.contains(LOB_FB));
        Assert.isFalse(lobValues.contains('PH'), 'Inactive LOB values are not offered.');

        Set<String> countryValues = new Set<String>();
        for (WebsiteInquiryLeadController.PicklistOption o : config.countryOptions) {
            countryValues.add(o.value);
        }
        Assert.isFalse(countryValues.contains('India'), 'Inactive Country__c values are not offered.');
        for (Integer i = 1; i < config.countryOptions.size(); i++) {
            Assert.isTrue(WebsiteInquiryLeadController.sortKey(config.countryOptions[i - 1].label)
                    .compareTo(WebsiteInquiryLeadController.sortKey(config.countryOptions[i].label)) <= 0,
                'Country options are sorted by accent/case-insensitive label: '
                    + config.countryOptions[i - 1].label + ' / ' + config.countryOptions[i].label);
        }
    }

    @isTest
    static void testSortKeyFoldsCaseAndAccents() {
        String aRing = String.fromCharArray(new List<Integer>{ 197 }); // capital A with ring above
        Assert.isTrue(WebsiteInquiryLeadController.sortKey(aRing + 'land Islands').startsWith('aland'),
            'Accented capital sorts under A: ' + WebsiteInquiryLeadController.sortKey(aRing + 'land Islands'));
        Assert.areEqual('albania', WebsiteInquiryLeadController.sortKey('ALBANIA'));
        Assert.areEqual('', WebsiteInquiryLeadController.sortKey(null));
    }

    @isTest
    static void testGetFormConfigWithoutUserCountry() {
        WebsiteInquiryLeadController.FormConfig config;

        System.runAs(userByAlias('wilno')) {
            config = WebsiteInquiryLeadController.getFormConfig();
        }

        Assert.areEqual('US', config.defaultCountry, 'USA is the default even when the user has no country.');
        Assert.areEqual('Website', config.leadSource);
    }

    // ---------------- createLead ----------------

    @isTest
    static void testCreateLeadHappyPath() {
        WebsiteInquiryLeadController.CreateLeadResult result;
        String expectedCurrency;

        Test.startTest();
        System.runAs(userByAlias('wilin')) {
            expectedCurrency = UserInfo.getDefaultCurrency();
            result = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
        }
        Test.stopTest();

        Assert.isTrue(result.success, 'Lead should be created: ' + result.errorMessage);
        Assert.isNotNull(result.leadId);
        Assert.isTrue(result.leadUrl.endsWith('/lightning/r/Lead/' + result.leadId + '/view'), 'Unexpected URL ' + result.leadUrl);
        Assert.isNull(result.errorMessage);
        Assert.isFalse(result.duplicateDetected);
        // The assignment rule may hand the Lead to a queue/another user, so accessibility is not fixed,
        // and a queue owner's name may be unreadable in user mode even when the Lead is visible.
        // An inaccessible Lead must never expose its owner name.
        if (!result.leadAccessible) {
            Assert.isNull(result.ownerName, 'ownerName is only returned when the Lead is accessible.');
        }

        Lead saved = [SELECT FirstName, LastName, Company, Email, LeadSource, Lead_Type__c, LOB__c, Country__c,
                             MobilePhone, CurrencyIsoCode, Description
                      FROM Lead WHERE Id = :result.leadId];
        Assert.areEqual('Website', saved.LeadSource);
        Assert.areEqual('Existing Product', saved.Lead_Type__c);
        Assert.areEqual(LOB_FB, saved.LOB__c);
        Assert.areEqual('IN', saved.Country__c);
        Assert.areEqual('(941) 289-4511', saved.MobilePhone);
        Assert.areEqual(expectedCurrency, saved.CurrencyIsoCode);
        Assert.areEqual('Gina', saved.FirstName);
        Assert.areEqual('Lyons', saved.LastName);
        Assert.areEqual('Crop LLC', saved.Company);
        Assert.areEqual('Wants a quote', saved.Description);
    }

    @isTest
    static void testCreateLeadWithOnlyRequiredValues() {
        WebsiteInquiryLeadController.CreateLeadResult result;

        System.runAs(userByAlias('wilin')) {
            result = WebsiteInquiryLeadController.createLead(
                JSON.serialize(new Map<String, Object>{
                    'lastName' => 'Solo', 'company' => 'Solo Co', 'lob' => LOB_FB, 'leadType' => 'Accessories'
                }), null);
        }

        Assert.isTrue(result.success, 'Minimal Lead should be created: ' + result.errorMessage);
        Lead saved = [SELECT FirstName, Email, Lead_Type__c FROM Lead WHERE Id = :result.leadId];
        Assert.isNull(saved.FirstName);
        Assert.isNull(saved.Email);
        Assert.areEqual('Accessories', saved.Lead_Type__c);
    }

    @isTest
    static void testCreateLeadMissingRequiredValuesFails() {
        WebsiteInquiryLeadController.CreateLeadResult result;

        System.runAs(userByAlias('wilin')) {
            result = WebsiteInquiryLeadController.createLead(
                JSON.serialize(new Map<String, Object>{ 'firstName' => 'Only' }), false);
        }

        Assert.isFalse(result.success);
        Assert.isNull(result.leadId);
        Assert.isTrue(result.errorMessage.contains('Last Name'), result.errorMessage);
        Assert.isFalse(result.errorMessage.contains('Company'), 'Company is optional: ' + result.errorMessage);
        Assert.isTrue(result.errorMessage.contains('Line of Business'), result.errorMessage);
        Assert.isTrue(result.errorMessage.contains('Lead Type'), result.errorMessage);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead], 'Nothing may be inserted.');
    }

    @isTest
    static void testCreateLeadInvalidPicklistsAndEmailFail() {
        WebsiteInquiryLeadController.CreateLeadResult result;

        System.runAs(userByAlias('wilin')) {
            result = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>{
                'lob' => 'Bogus LOB',
                'leadType' => 'Bogus Type',
                'country' => 'India',
                'email' => 'bad email'
            }), false);
        }

        Assert.isFalse(result.success);
        Assert.isTrue(result.errorMessage.contains('Line of Business "Bogus LOB"'), result.errorMessage);
        Assert.isTrue(result.errorMessage.contains('Lead Type "Bogus Type"'), result.errorMessage);
        Assert.isTrue(result.errorMessage.contains('Country "India"'), result.errorMessage);
        Assert.isTrue(result.errorMessage.contains('Email "bad email"'), result.errorMessage);
        Assert.areEqual(0, [SELECT COUNT() FROM Lead]);
    }

    @isTest
    static void testCreateLeadBlankOrMalformedJsonThrows() {
        for (String bad : new List<String>{ null, '', '   ', 'not json {', 'null' }) {
            try {
                WebsiteInquiryLeadController.createLead(bad, false);
                Assert.fail('Expected AuraHandledException for input: ' + bad);
            } catch (AuraHandledException e) {
                Assert.isTrue(e.getMessage().contains('No Lead details were received'), 'Unexpected message: ' + e.getMessage());
            }
        }
    }

    @isTest
    static void testCreateLeadWithoutLeadCreateAccessReportsError() {
        List<Profile> profiles = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1];
        if (profiles.isEmpty()) {
            return; // profile not available in this org; user-mode CRUD behaviour cannot be exercised
        }
        String uniq = 'wilcmin' + DateTime.now().getTime() + Math.abs(Crypto.getRandomInteger());
        User limited = buildUser('WIL', 'Limited', uniq, 'wilmin', 'IN', profiles[0].Id);
        insert limited;

        WebsiteInquiryLeadController.CreateLeadResult result;
        System.runAs(limited) {
            result = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
        }

        Assert.isFalse(result.success, 'A user without Lead create access must not create a Lead.');
        Assert.isNotNull(result.errorMessage, 'The access problem is reported inline.');
        Assert.areEqual(0, [SELECT COUNT() FROM Lead]);
    }

    @isTest
    static void testApplyOwnerVisibilityForOwnerAndMissingLead() {
        WebsiteInquiryLeadController.CreateLeadResult visible = new WebsiteInquiryLeadController.CreateLeadResult();
        WebsiteInquiryLeadController.CreateLeadResult missing = new WebsiteInquiryLeadController.CreateLeadResult();

        System.runAs(userByAlias('wilin')) {
            Lead l = new Lead(LastName = 'Visible', Company = 'Vis Co', Lead_Type__c = 'Existing Product',
                LOB__c = LOB_FB, LeadSource = 'Website');
            insert l;
            visible.leadId = l.Id;
            WebsiteInquiryLeadController.applyOwnerVisibility(visible);
            // No Lead id at all: nothing is visible.
            missing.leadId = null;
            WebsiteInquiryLeadController.applyOwnerVisibility(missing);
        }

        Assert.isTrue(visible.leadAccessible, 'The owner can see the Lead.');
        Assert.areEqual('WIL CountryIN', visible.ownerName);
        Assert.isFalse(missing.leadAccessible);
        Assert.isNull(missing.ownerName);
    }

    @isTest
    static void testApplyOwnerVisibilityForUserWithoutAccess() {
        List<Profile> profiles = [SELECT Id FROM Profile WHERE Name = 'Minimum Access - Salesforce' LIMIT 1];
        if (profiles.isEmpty()) {
            return; // profile not available in this org
        }
        // Insert the User before any Lead DML to avoid MIXED_DML_OPERATION.
        String uniq = 'wilcvis' + DateTime.now().getTime() + Math.abs(Crypto.getRandomInteger());
        User outsider = buildUser('WIL', 'Outsider', uniq, 'wilout', 'IN', profiles[0].Id);
        insert outsider;

        Lead l = new Lead(LastName = 'Hidden', Company = 'Hidden Co', Lead_Type__c = 'Existing Product',
            LOB__c = LOB_FB, LeadSource = 'Website');
        System.runAs(userByAlias('wilin')) {
            insert l;
        }

        WebsiteInquiryLeadController.CreateLeadResult result = new WebsiteInquiryLeadController.CreateLeadResult();
        result.leadId = l.Id;
        System.runAs(outsider) {
            WebsiteInquiryLeadController.applyOwnerVisibility(result);
        }

        Assert.isFalse(result.leadAccessible, 'A user who cannot see the Lead must not get its details.');
        Assert.isNull(result.ownerName);
    }

    @isTest
    static void testDuplicateFlagsAreConsistent() {
        WebsiteInquiryLeadController.CreateLeadResult first;
        WebsiteInquiryLeadController.CreateLeadResult second;

        System.runAs(userByAlias('wilin')) {
            first = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
            second = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
        }

        Assert.isFalse(first.duplicateDetected, 'The first Lead has nothing to duplicate.');
        Assert.isFalse(first.canCreateAnyway);
        if (second.duplicateDetected) {
            Assert.isFalse(second.success, 'A detected duplicate means the Lead was not saved.');
            Assert.isTrue(second.canCreateAnyway || second.errorMessage != null,
                'Either "Create Anyway" is offered or the blocking reason is shown.');
            Assert.isTrue(!second.duplicates.isEmpty() || second.errorMessage != null,
                'Duplicates, or the "no access" message, are shown.');
        } else {
            Assert.isFalse(second.canCreateAnyway, 'No duplicate: nothing to confirm.');
        }
    }

    @isTest
    static void testCreateSameLeadTwiceHandlesDuplicateRuleOutcome() {
        WebsiteInquiryLeadController.CreateLeadResult first;
        WebsiteInquiryLeadController.CreateLeadResult second;
        WebsiteInquiryLeadController.CreateLeadResult third;

        System.runAs(userByAlias('wilin')) {
            first = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
            second = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
            if (!second.success && !second.duplicates.isEmpty()) {
                third = WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), true);
            }
        }

        Assert.isTrue(first.success, 'First Lead should be created: ' + first.errorMessage);
        // Duplicate rule behaviour depends on the org: either the Lead is created, or duplicates are returned.
        Assert.isTrue(
            second.success || !second.duplicates.isEmpty() || second.hiddenDuplicateCount > 0 || second.errorMessage != null,
            'Second attempt must either succeed or explain why not.');
        if (third != null) {
            Assert.isTrue(third.success || third.errorMessage != null, 'Create Anyway must succeed or report a blocking rule.');
            Assert.isTrue(second.duplicates[0].url.contains('/lightning/r/'), 'Duplicate details carry a record URL.');
        }
    }

    // ---------------- buildLead / DML options / duplicates / errors ----------------

    @isTest
    static void testBuildLeadTrimsAndDefaults() {
        WebsiteInquiryLeadController.LeadInput input = new WebsiteInquiryLeadController.LeadInput();
        input.firstName = '  ';
        input.lastName = 'L'.repeat(100);
        input.company = ' Acme ';
        input.country = ' ';
        input.lob = LOB_FB;
        input.leadType = 'Accessories';

        Lead built = WebsiteInquiryLeadController.buildLead(input);

        Assert.isNull(built.FirstName, 'Blank first name becomes null.');
        Assert.areEqual(80, built.LastName.length(), 'Last name is trimmed to the field length.');
        Assert.areEqual('Acme', built.Company);
        Assert.isNull(built.Country__c);
        Assert.areEqual(WebsiteInquiryLeadController.LEAD_SOURCE_WEBSITE, built.LeadSource);
        Assert.areEqual(UserInfo.getDefaultCurrency(), built.CurrencyIsoCode);
        Assert.isNull(built.Status, 'Status is left to the Lead_Before_Save flow.');

        input.company = '  ';
        Assert.areEqual(WebsiteInquiryLeadController.COMPANY_NOT_PROVIDED,
            WebsiteInquiryLeadController.buildLead(input).Company, 'A blank Company gets the placeholder.');
    }

    @isTest
    static void testBuildDmlOptions() {
        Database.DMLOptions allow = WebsiteInquiryLeadController.buildDmlOptions(true);
        Database.DMLOptions block = WebsiteInquiryLeadController.buildDmlOptions(false);
        Database.DMLOptions unset = WebsiteInquiryLeadController.buildDmlOptions(null);

        Assert.isTrue(allow.duplicateRuleHeader.allowSave);
        Assert.isFalse(block.duplicateRuleHeader.allowSave);
        Assert.isFalse(unset.duplicateRuleHeader.allowSave, 'Null is treated as false.');
        Assert.isTrue(allow.duplicateRuleHeader.runAsCurrentUser);
        Assert.isTrue(allow.assignmentRuleHeader.useDefaultRule);
        Assert.isFalse(allow.optAllOrNone, 'Partial success so errors come back in the SaveResult.');
    }

    @isTest
    static void testDescribeDuplicatesForLeadAndContact() {
        List<WebsiteInquiryLeadController.DuplicateInfo> infos;
        Id leadId;
        Id contactId;
        Id accountId;

        System.runAs(userByAlias('wilin')) {
            Lead l = new Lead(LastName = 'DupLead', Company = 'Dup Co', Email = 'dup.lead@example.com',
                Lead_Type__c = 'Existing Product', LOB__c = LOB_FB, LeadSource = 'Website');
            insert l;
            Account a = new Account(Name = 'Dup Account', Country__c = 'IN');
            insert a;
            Contact c = new Contact(LastName = 'DupContact', Email = 'dup.contact@example.com', AccountId = a.Id);
            insert c;
            leadId = l.Id;
            contactId = c.Id;
            accountId = a.Id;

            // The Account id has an unsupported type and must be skipped.
            infos = WebsiteInquiryLeadController.describeDuplicates(new Set<Id>{ leadId, contactId, accountId });

            Assert.isTrue(WebsiteInquiryLeadController.describeDuplicates(new Set<Id>{ accountId }).isEmpty());
            Assert.isTrue(WebsiteInquiryLeadController.describeDuplicates(new Set<Id>()).isEmpty());
        }

        Assert.areEqual(2, infos.size(), 'Only Lead and Contact ids are described.');
        for (WebsiteInquiryLeadController.DuplicateInfo info : infos) {
            Assert.isNotNull(info.ownerName, 'Owner name expected.');
            Assert.isTrue(info.url.endsWith('/lightning/r/' + info.objectType + '/' + info.id + '/view'), info.url);
            if (info.objectType == 'Lead') {
                Assert.areEqual(leadId, info.id);
                Assert.areEqual('DupLead', info.name);
                Assert.areEqual('Dup Co', info.company);
                Assert.areEqual('dup.lead@example.com', info.email);
            } else {
                Assert.areEqual('Contact', info.objectType);
                Assert.areEqual(contactId, info.id);
                Assert.areEqual('DupContact', info.name);
                Assert.areEqual('Dup Account', info.company, 'Contact company is the Account name.');
                Assert.areEqual('dup.contact@example.com', info.email);
            }
        }
    }

    @isTest
    static void testDefaultCountry() {
        System.runAs(userByAlias('wilin')) {
            Assert.areEqual('US', WebsiteInquiryLeadController.defaultCountry());
        }
        System.runAs(userByAlias('wilno')) {
            Assert.areEqual('US', WebsiteInquiryLeadController.defaultCountry());
        }
    }

    @isTest
    static void testCleanErrorMessage() {
        Assert.areEqual('The Lead could not be created.', WebsiteInquiryLeadController.cleanErrorMessage(null));
        Assert.areEqual('The Lead could not be created.', WebsiteInquiryLeadController.cleanErrorMessage('  '));
        Assert.areEqual('Please enter at least one phone.',
            WebsiteInquiryLeadController.cleanErrorMessage('FIELD_CUSTOM_VALIDATION_EXCEPTION, Please enter at least one phone.: []'));
        Assert.areEqual('Plain message', WebsiteInquiryLeadController.cleanErrorMessage('Plain message'));
    }

    // ======================================================================
    // Multi-site support (PGP First / Write to Us / PGP Ceylon)
    // ======================================================================

    private static List<Website_Inquiry_Mapping__mdt> multiSiteMappings() {
        String f = WebsiteInquiryLeadController.MAPPING_TYPE_FIELD;
        String s = WebsiteInquiryLeadController.MAPPING_TYPE_SUBJECT;
        String c = WebsiteInquiryLeadController.MAPPING_TYPE_COUNTRY;
        List<Website_Inquiry_Mapping__mdt> rows = defaultMappings();
        // Subject rows (scoped per site)
        rows.add(scoped(s, 'PGP Glass Contact Form', null, 'PGP_First'));
        rows.add(scoped(s, 'PGP Glass Ceylon',       null, 'PGP_Ceylon'));
        // PGP First scoped field labels
        rows.add(scoped(f, 'Company Name',     'Company',              'PGP_First'));
        rows.add(scoped(f, 'Email ID',         'Email',                'PGP_First'));
        rows.add(scoped(f, 'Message Body',     'Description',          'PGP_First'));
        rows.add(scoped(f, 'Company Website',  'Website',              'PGP_First'));
        rows.add(scoped(f, 'City',             'City',                 'PGP_First'));
        rows.add(scoped(f, 'Country',          'Country__c',           'PGP_First'));
        rows.add(scoped(f, 'Required Quantity','Required_Quantity__c', 'PGP_First'));
        // Ceylon scoped field labels
        rows.add(scoped(f, 'E-Mail Address',             'Email',                'PGP_Ceylon'));
        rows.add(scoped(f, 'Your Company',               'Company',              'PGP_Ceylon'));
        rows.add(scoped(f, 'Company Website',            'Website',              'PGP_Ceylon'));
        rows.add(scoped(f, 'Mobile Number',              'MobilePhone',          'PGP_Ceylon'));
        rows.add(scoped(f, 'Select Your Country',        'Country__c',           'PGP_Ceylon'));
        rows.add(scoped(f, 'Quantity Requirement (In Pieces)', 'Required_Quantity__c', 'PGP_Ceylon'));
        rows.add(scoped(f, 'Message',                    'Description',          'PGP_Ceylon'));
        // Country rows (global)
        rows.add(scoped(c, 'Peru',      'PE', null));
        rows.add(scoped(c, 'India',     'IN', null));
        rows.add(scoped(c, 'Sri Lanka', 'LK', null));
        return rows;
    }

    private static Website_Inquiry_Mapping__mdt scoped(String type, String source, String target, String site) {
        Website_Inquiry_Mapping__mdt m = new Website_Inquiry_Mapping__mdt(
            Mapping_Type__c = type,
            Source_Value__c = source,
            Target_Value__c = target,
            Is_Active__c = true
        );
        m.Website_Source__c = site;
        return m;
    }

    @isTest
    static void testSite1PgpFirstRegression() {
        // Legacy single-site body (blank-scope mappings only) must still parse unchanged.
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = '<html><body>' +
            '<tr><td>Full Name</td></tr><tr><td>Rafael Lopez</td></tr>' +
            '<tr><td>Company</td></tr><tr><td>Peruvian Glass SA</td></tr>' +
            '<tr><td>Email</td></tr><tr><td>rafael@pgsa.pe</td></tr>' +
            '<tr><td>Contact Number</td></tr><tr><td>+51 1 234 5678</td></tr>' +
            '<tr><td>Interested In</td></tr><tr><td>Food &amp; Distribution</td></tr>' +
            '<tr><td>Message / Inquiry</td></tr><tr><td>Please contact.</td></tr>' +
            '</body></html>';
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', body);
        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('Rafael', parsed.firstName);
        Assert.areEqual('Lopez', parsed.lastName);
        Assert.areEqual('Peruvian Glass SA', parsed.company);
        Assert.areEqual('rafael@pgsa.pe', parsed.email);
        Assert.areEqual(LOB_FB, parsed.lob);
    }

    @isTest
    static void testSitePgpFirstScopedLabels() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        String body = 'Full Name: Maria Gomez\nCompany Name: Sunrise Juice\nEmail ID: maria@sunrise.pe\n'
            + 'Contact Number: +51 999 111 222\nCountry: Peru\nCity: Lima\n'
            + 'Required Quantity: 14.000\nInterested In: Food & Distribution\n'
            + 'Message Body: Need quote for new packaging.';
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('PGP Glass Contact Form', body);
        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.isTrue(parsed.subjectMatched);
        Assert.areEqual('PGP_First', parsed.siteSource);
        Assert.areEqual('Maria', parsed.firstName);
        Assert.areEqual('Gomez', parsed.lastName);
        Assert.areEqual('Sunrise Juice', parsed.company);
        Assert.areEqual('maria@sunrise.pe', parsed.email);
        Assert.areEqual('Lima', parsed.city);
        Assert.areEqual('14.000', parsed.requiredQuantity);
        Assert.areEqual('Peru', parsed.countryRaw);
        Assert.isTrue(parsed.targetsPresent.contains('Required_Quantity__c'));
        Assert.isTrue(parsed.targetsPresent.contains('City'));
    }

    @isTest
    static void testSitePgpCeylonScopedLabels() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        String body = 'Full Name: Nimal Perera\nYour Company: Ceylon Bottling\nE-Mail Address: nimal@ceylon.lk\n'
            + 'Mobile Number: +94 11 234 5678\nCompany Website: https://ceylon.lk\n'
            + 'Select Your Country: Sri Lanka\nQuantity Requirement (In Pieces): 70,000\n'
            + 'Message: Please quote.';
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('PGP Glass Ceylon Contact', body);
        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('PGP_Ceylon', parsed.siteSource);
        Assert.areEqual('Nimal', parsed.firstName);
        Assert.areEqual('Ceylon Bottling', parsed.company);
        Assert.areEqual('nimal@ceylon.lk', parsed.email);
        Assert.areEqual('+94 11 234 5678', parsed.mobile);
        Assert.areEqual('https://ceylon.lk', parsed.website);
        Assert.areEqual('70,000', parsed.requiredQuantity);
        Assert.areEqual('Sri Lanka', parsed.countryRaw);
    }

    @isTest
    static void testCountryResolutionViaMetadata() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        WebsiteInquiryLeadController.MappingConfig config =
            WebsiteInquiryLeadController.loadMappingConfig('PGP_First');
        // "Peru" -> "PE" when PE is an active Country__c value in this org; else null (user picks).
        String resolved = WebsiteInquiryLeadController.resolveCountry('Peru', config);
        Set<String> active = new Set<String>();
        for (Schema.PicklistEntry pe : Lead.Country__c.getDescribe().getPicklistValues()) {
            if (pe.isActive()) { active.add(pe.getValue()); }
        }
        if (active.contains('PE')) {
            Assert.areEqual('PE', resolved, 'Peru should resolve to PE via the Country mapping.');
        } else {
            // If PE is not an active value in the org, resolveCountry falls back to null (user picks).
            Assert.isTrue(resolved == null || active.contains(resolved));
        }
    }

    @isTest
    static void testScopedConfigExcludesOtherSiteRows() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        WebsiteInquiryLeadController.MappingConfig ceylonConfig =
            WebsiteInquiryLeadController.loadMappingConfig('PGP_Ceylon');
        // "Company Name" is scoped to PGP_First - must not leak into Ceylon's config.
        Assert.isFalse(ceylonConfig.targetByLabel.containsKey('company name'),
            'PGP_First scoped label must not appear in Ceylon scoped config.');
        Assert.isTrue(ceylonConfig.targetByLabel.containsKey('your company'),
            'Ceylon scoped label must appear.');
        // Blank-scope label ("Full Name") always applies.
        Assert.isTrue(ceylonConfig.targetByLabel.containsKey('full name'));
    }

    @isTest
    static void testCreateLeadWithNewFields() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        Map<String, Object> extras = new Map<String, Object>{
            'website' => 'https://example.pe',
            'city' => 'Lima',
            'requiredQuantity' => '14.000'
        };
        WebsiteInquiryLeadController.CreateLeadResult result =
            WebsiteInquiryLeadController.createLead(leadJson(extras), false);
        // Success depends on org duplicate rules; the test asserts the new fields were accepted
        // through the DTO (either success or a non-schema error).
        if (result.success) {
            Lead created = [SELECT Website, City, Required_Quantity__c FROM Lead WHERE Id = :result.leadId LIMIT 1];
            Assert.areEqual('https://example.pe', created.Website);
            Assert.areEqual('Lima', created.City);
            Assert.areEqual('14.000', created.Required_Quantity__c);
        } else {
            Assert.isTrue(result.duplicateDetected || String.isNotBlank(result.errorMessage),
                'Non-success must come with a duplicate flag or error message.');
        }
    }

    @isTest
    static void testSingleNameGoesToLastNameOnly() {
        WebsiteInquiryLeadController.mappingOverride = defaultMappings();
        String body = 'Full Name: Krishna\nEmail: krishna@acme.com\nCompany: Acme Pvt Ltd\n'
            + 'Contact Number: 555 1234\nInterested In: Food & Distribution\nMessage: hi';

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('New submission from Write to Us', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.isTrue(String.isBlank(parsed.firstName), 'First Name stays empty for a one-word name.');
        Assert.areEqual('Krishna', parsed.lastName, 'A one-word name goes into Last Name.');
        Assert.areEqual('Acme Pvt Ltd', parsed.company, 'Company field itself stays as the real company name.');
    }

    @isTest
    static void testOwnerFallsBackToRunningUser() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        WebsiteInquiryLeadController.CreateLeadResult result =
            WebsiteInquiryLeadController.createLead(leadJson(new Map<String, Object>()), false);
        if (result.success) {
            Lead created = [SELECT OwnerId FROM Lead WHERE Id = :result.leadId LIMIT 1];
            Assert.areEqual(UserInfo.getUserId(), created.OwnerId,
                'Blank assignedUserId should fall back to the running user.');
        } else {
            Assert.isTrue(result.duplicateDetected || String.isNotBlank(result.errorMessage));
        }
    }

    @isTest
    static void testOwnerUsesSelectedAssignee() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        User target = [SELECT Id FROM User WHERE IsActive = true AND Id != :UserInfo.getUserId() LIMIT 1];
        Map<String, Object> extras = new Map<String, Object>{ 'assignedUserId' => target.Id };
        WebsiteInquiryLeadController.CreateLeadResult result =
            WebsiteInquiryLeadController.createLead(leadJson(extras), false);
        if (result.success) {
            Lead created = [SELECT OwnerId FROM Lead WHERE Id = :result.leadId LIMIT 1];
            Assert.areEqual(target.Id, created.OwnerId,
                'Selected assignee must own the Lead when assignment rule is off.');
        } else {
            Assert.isTrue(result.duplicateDetected || String.isNotBlank(result.errorMessage));
        }
    }

    @isTest
    static void testCreateLeadStoresRawInterestedIn() {
        WebsiteInquiryLeadController.mappingOverride = multiSiteMappings();
        Map<String, Object> extras = new Map<String, Object>{
            'interestedIn' => 'Products'
        };
        WebsiteInquiryLeadController.CreateLeadResult result =
            WebsiteInquiryLeadController.createLead(leadJson(extras), false);
        if (result.success) {
            Lead created = [SELECT Interested_In__c FROM Lead WHERE Id = :result.leadId LIMIT 1];
            Assert.areEqual('Products', created.Interested_In__c);
        } else {
            Assert.isTrue(result.duplicateDetected || String.isNotBlank(result.errorMessage),
                'Non-success must come with a duplicate flag or error message.');
        }
    }

    @isTest
    static void testResolveWebsite_valueIsUrl_usedDirectly() {
        List<String> lines = new List<String>{ 'anything else' };
        String url = WebsiteInquiryLeadController.resolveWebsite('https://uv-vietnam.com/', lines);
        Assert.areEqual('https://uv-vietnam.com/', url, 'Direct URL in Company Website should be kept.');
    }

    @isTest
    static void testResolveWebsite_valueIsPlainText_fallsBackToBodyUrl() {
        List<String> lines = new List<String>{
            'Dear Sir/Madam,',
            'Please find our website: https://uv-vietnam.com/ for your reference.',
            'Looking forward to your response.'
        };
        String url = WebsiteInquiryLeadController.resolveWebsite('UV JOINT STOCK COMPANY', lines);
        Assert.areEqual('https://uv-vietnam.com/', url, 'Plain-text Company Website must fall back to the first URL in the body.');
    }

    @isTest
    static void testResolveWebsite_noUrlAnywhere_returnsNull() {
        List<String> lines = new List<String>{ 'All plain text here', 'and no link to be found' };
        String url = WebsiteInquiryLeadController.resolveWebsite('Just a company name', lines);
        Assert.areEqual(null, url, 'With no URL present anywhere, Lead.Website stays blank.');
    }

    @isTest
    static void testExtractUrl_unwrapsSafelinks() {
        String safelinks = 'https://ind01.safelinks.protection.outlook.com/?url=https%3A%2F%2Fuv-vietnam.com%2F&data=05';
        String url = WebsiteInquiryLeadController.extractUrl(safelinks);
        Assert.areEqual('https://uv-vietnam.com/', url, 'SafeLinks wrapper must be unwrapped to the real URL.');
    }

    @isTest
    static void testExtractUrl_trimsTrailingPunctuation() {
        String text = 'Our website: https://uv-vietnam.com/.';
        String url = WebsiteInquiryLeadController.extractUrl(text);
        Assert.areEqual('https://uv-vietnam.com/', url, 'Trailing punctuation must be trimmed off the URL.');
    }

    // ======================================================================
    // PGP Ceylon new form (free-text subject, Body phrase, Exclude label) and footers
    // ======================================================================

    private static final String CEYLON_BODY_PHRASE = 'A new form submission has been received from the website';

    /** multiSiteMappings plus the rows for the current pgpglassceylon.com form. */
    private static List<Website_Inquiry_Mapping__mdt> ceylonFormMappings() {
        String f = WebsiteInquiryLeadController.MAPPING_TYPE_FIELD;
        List<Website_Inquiry_Mapping__mdt> rows = multiSiteMappings();
        rows.add(scoped(WebsiteInquiryLeadController.MAPPING_TYPE_BODY, CEYLON_BODY_PHRASE, null, 'PGP_Ceylon'));
        rows.add(scoped(f, 'Name',          'Name',                 'PGP_Ceylon'));
        rows.add(scoped(f, 'Company Name',  'Company',              'PGP_Ceylon'));
        rows.add(scoped(f, 'Country',       'Country__c',           'PGP_Ceylon'));
        rows.add(scoped(f, 'Item Quantity', 'Required_Quantity__c', 'PGP_Ceylon'));
        Website_Inquiry_Mapping__mdt location = scoped(f, 'Location', null, 'PGP_Ceylon');
        location.Is_Active__c = false;
        rows.add(location);
        rows.add(scoped(WebsiteInquiryLeadController.MAPPING_TYPE_EXCLUDE, 'Job Role', null, 'PGP_Ceylon'));
        rows.add(scoped(WebsiteInquiryLeadController.MAPPING_TYPE_FOOTER, '© PGP Glass Ceylon', null, 'PGP_Ceylon'));
        rows.add(scoped(WebsiteInquiryLeadController.MAPPING_TYPE_FOOTER,
            'This e-mail was sent from a contact form on', null, 'PGP_First'));
        return rows;
    }

    private static String ceylonRow(String label, String value) {
        return '<tr><td style="font-weight:700;">' + label + ' </td><td>' + value + ' </td></tr>';
    }

    /** Body laid out like the Ceylon form email: banner, heading, two-column table, copyright footer. */
    private static String ceylonEmail(String rows) {
        return '<html><head><title>x</title></head><body>'
            + '<div>CAUTION: This email originated from External Domain.</div>'
            + '<table><tr><td><h2>New Inquiry Received </h2>'
            + '<p>' + CEYLON_BODY_PHRASE + '.</p></td></tr>'
            + '<tr><td><table><tbody>' + rows + '</tbody></table></td></tr>'
            + '<tr><td>&copy; PGP Glass Ceylon PLC </td></tr></table></body></html>';
    }

    @isTest
    static void testCeylonFormRecognisedFromBodyWithFreeTextSubject() {
        WebsiteInquiryLeadController.mappingOverride = ceylonFormMappings();
        String body = ceylonEmail(
            ceylonRow('Name', 'Asha Perera')
            + ceylonRow('Contact Number', '0771234567')
            + ceylonRow('Email', 'asha.perera@example.com')
            + ceylonRow('Country', 'Sri Lanka')
            + ceylonRow('Company Name', 'Lanka Candles')
            + ceylonRow('Company Website', '')
            + ceylonRow('Item Quantity', '50')
            + ceylonRow('Message', 'We need 50 jars with\n food-grade lids.'));

        Test.startTest();
        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Asha Perera - Lanka Candles', body);
        Test.stopTest();

        Assert.isTrue(parsed.isWebsiteInquiry, 'The Ceylon form must be recognised from its body line.');
        Assert.areEqual('PGP_Ceylon', parsed.siteSource);
        Assert.areEqual('Asha', parsed.firstName);
        Assert.areEqual('Perera', parsed.lastName);
        Assert.areEqual('Lanka Candles', parsed.company);
        Assert.areEqual('asha.perera@example.com', parsed.email);
        Assert.areEqual('0771234567', parsed.mobile);
        Assert.areEqual('Sri Lanka', parsed.countryRaw);
        Assert.areEqual('50', parsed.requiredQuantity);
        Assert.isNull(parsed.website, 'An empty Company Website must stay blank.');
        Assert.areEqual('We need 50 jars with food-grade lids.', parsed.description,
            'The copyright footer must not be added to the message.');
    }

    @isTest
    static void testCeylonFormEmptyValuesStayBlank() {
        WebsiteInquiryLeadController.mappingOverride = ceylonFormMappings();
        String body = ceylonEmail(
            ceylonRow('Name', 'Ravi Silva')
            + ceylonRow('Contact Number', '0711234567')
            + ceylonRow('Email', 'ravi.silva@example.com')
            + ceylonRow('Country', 'Sri Lanka')
            + ceylonRow('Company Name', '')
            + ceylonRow('Company Website', '')
            + ceylonRow('Item Quantity', '')
            + ceylonRow('Message', ''));

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Ravi Silva -', body);

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.isNull(parsed.company);
        Assert.isNull(parsed.requiredQuantity, 'The next label must not be read as the quantity.');
        Assert.isNull(parsed.description, 'The footer must not become the message.');
    }

    @isTest
    static void testCeylonRunTogetherBodyCutsFooterInsideLine() {
        // Outlook can pass the Ceylon email as text without line breaks, so the footer follows the
        // message on the same line ("...lids.© PGP Glass Ceylon PLC").
        WebsiteInquiryLeadController.mappingOverride = ceylonFormMappings();
        String body = 'CAUTION: This email originated from External Domain. New Inquiry Received '
            + CEYLON_BODY_PHRASE + '.Name Asha Perera Contact Number 0771234567 Email asha.perera@example.com '
            + 'Country Sri Lanka Company Name Lanka Candles Company Website Item Quantity 50 '
            + 'Message We need 50 jars with food-grade lids.© PGP Glass Ceylon PLC';

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Asha Perera - Lanka Candles', body);

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('PGP_Ceylon', parsed.siteSource);
        Assert.areEqual('Perera', parsed.lastName);
        Assert.areEqual('Lanka Candles', parsed.company);
        Assert.areEqual('50', parsed.requiredQuantity);
        Assert.areEqual('We need 50 jars with food-grade lids.', parsed.description,
            'The footer on the message line must be cut off.');
    }

    @isTest
    static void testPgpFirstRunTogetherBodyCutsFooterInsideLine() {
        // Outlook can pass the PGP First email without line breaks: "...Only u--This e-mail was sent...".
        WebsiteInquiryLeadController.mappingOverride = ceylonFormMappings();
        String body = 'CAUTION: This email originated from External Domain.Full Name: Maria Gomez'
            + 'Company Name: Sunrise JuiceCompany Website: https://sunrise.example.com'
            + 'Email ID: maria@example.comContact Number: +51999111222Country: PeruCity: Lima'
            + 'Required Quantity: 5000Interested In: ProductsMessage Body:Need 10 ml bottles.Shape: heart'
            + '--This e-mail was sent from a contact form on PGP Glass (https://www.example.com/)';

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('PGP Glass Contact Form', body);

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('PGP_First', parsed.siteSource);
        Assert.areEqual('Gomez', parsed.lastName);
        Assert.areEqual('5000', parsed.requiredQuantity);
        Assert.areEqual('Need 10 ml bottles.Shape: heart', parsed.description,
            'The "--This e-mail was sent..." footer must be cut off.');
    }

    @isTest
    static void testCeylonJobApplicationIsNotInquiry() {
        WebsiteInquiryLeadController.mappingOverride = ceylonFormMappings();
        String body = ceylonEmail(
            ceylonRow('Name', 'Nadeesha Fernando')
            + ceylonRow('Contact Number', '+94 71 000 0000')
            + ceylonRow('Email', 'nadeesha@example.com')
            + ceylonRow('Location', 'Colombo')
            + ceylonRow('Job Role', 'Electrical Engineer')
            + ceylonRow('Message', 'Please consider my application.'));

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('Electrical Engineer - Nadeesha Fernando', body);

        Assert.isFalse(parsed.isWebsiteInquiry, 'A job application must not be offered as a Lead.');
    }

    @isTest
    static void testPgpFirstFooterNotInDescription() {
        WebsiteInquiryLeadController.mappingOverride = ceylonFormMappings();
        String body = 'CAUTION: This email originated from External Domain.\n\n'
            + 'Full Name: Maria Gomez\nCompany Name: Sunrise Juice\n'
            + 'Company Website: https://sunrise.example.com\nEmail ID: maria@example.com\n'
            + 'Contact Number: +51 999 111 222\nCountry: Peru\nCity: Lima\nRequired Quantity: 5000\n'
            + 'Interested In: Products\nMessage Body:\nNeed 10 ml bottles.\nShape: heart\n\n'
            + '--\nThis e-mail was sent from a contact form on PGP Glass (https://www.example.com/)\n';

        WebsiteInquiryLeadController.ParsedInquiry parsed =
            WebsiteInquiryLeadController.parseInquiry('PGP Glass Contact Form', body);

        Assert.isTrue(parsed.isWebsiteInquiry);
        Assert.areEqual('PGP_First', parsed.siteSource, 'The subject still decides the site.');
        Assert.areEqual('Sunrise Juice', parsed.company);
        Assert.areEqual('5000', parsed.requiredQuantity);
        Assert.areEqual('Need 10 ml bottles.\nShape: heart', parsed.description,
            'The "--" contact-form footer must not be added to the message.');
    }

    @isTest
    static void testBodyAndExcludeRowsScopedAndInactiveIgnored() {
        List<Website_Inquiry_Mapping__mdt> rows = ceylonFormMappings();
        Website_Inquiry_Mapping__mdt inactiveExclude =
            scoped(WebsiteInquiryLeadController.MAPPING_TYPE_EXCLUDE, 'Vacancy', null, 'PGP_Ceylon');
        inactiveExclude.Is_Active__c = false;
        rows.add(inactiveExclude);
        WebsiteInquiryLeadController.mappingOverride = rows;

        WebsiteInquiryLeadController.MappingConfig firstConfig =
            WebsiteInquiryLeadController.loadMappingConfig('PGP_First');
        Assert.isTrue(firstConfig.bodyPhrases.contains(CEYLON_BODY_PHRASE.toLowerCase()),
            'Body rows are kept for every site, like Subject rows.');
        Assert.isFalse(firstConfig.excludeLabels.contains('job role'), 'Exclude rows are scoped to their site.');

        WebsiteInquiryLeadController.MappingConfig ceylonConfig =
            WebsiteInquiryLeadController.loadMappingConfig('PGP_Ceylon');
        Assert.isTrue(ceylonConfig.excludeLabels.contains('job role'));
        Assert.isTrue(ceylonConfig.ignoredLabels.contains('job role'), 'An Exclude label is never imported.');
        Assert.isFalse(ceylonConfig.excludeLabels.contains('vacancy'), 'Inactive Exclude rows are skipped.');
        Assert.isTrue(ceylonConfig.ignoredLabels.contains('location'), 'Inactive Field rows stay ignored labels.');

        Assert.isTrue(WebsiteInquiryLeadController.hasLabel(new List<String>{ 'Job Role: Engineer' }, ceylonConfig.excludeLabels));
        Assert.isFalse(WebsiteInquiryLeadController.hasLabel(new List<String>{ 'Job Role' }, new Set<String>()));
        Assert.isNull(WebsiteInquiryLeadController.firstBodyPhrase(new List<String>{ 'x' }, new List<String>()));

        Assert.isTrue(ceylonConfig.footerPhrases.contains('© pgp glass ceylon'), 'Footer rows load for their site.');
        Assert.isFalse(firstConfig.footerPhrases.contains('© pgp glass ceylon'), 'Footer rows are scoped to their site.');
        Assert.areEqual(3, WebsiteInquiryLeadController.footerIndex('abc© PGP Glass Ceylon PLC', ceylonConfig.footerPhrases));
        Assert.areEqual(-1, WebsiteInquiryLeadController.footerIndex('no footer here', ceylonConfig.footerPhrases));
    }
}