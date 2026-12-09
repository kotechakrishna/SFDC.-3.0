/**
 * AccountExportPdfController
 * --------------------------
 * VF page controller for rendering Account details as a downloadable PDF.
 * Driven entirely by the Account "Export Records" field set (Export_Records)
 * — the same field set used by AccountImportExportController — so adding,
 * removing, or reordering fields in Setup changes the PDF with no code change.
 */
public with sharing class AccountExportPdfController {
    private static final String PDF_FIELD_SET_NAME = 'Export_Records';

    public String accountName { get; private set; }
    public String generatedDate { get; private set; }
    public List<FieldRow> fieldRows { get; private set; }
    public Boolean hasError { get; private set; }
    public String errorMessage { get; private set; }

    public AccountExportPdfController() {
        fieldRows = new List<FieldRow>();
        hasError = false;
        generatedDate = Date.today().format();

        String accountId = ApexPages.currentPage().getParameters().get('id');
        if (String.isBlank(accountId)) {
            hasError = true;
            errorMessage = 'No Account ID provided.';
            return;
        }

        Schema.FieldSet fieldSet = Schema.SObjectType.Account.fieldSets.getMap()
            .get(PDF_FIELD_SET_NAME);
        if (fieldSet == null) {
            hasError = true;
            errorMessage = 'The "' + PDF_FIELD_SET_NAME + '" field set is not configured on Account.';
            return;
        }

        List<Schema.FieldSetMember> members = fieldSet.getFields();

        Set<String> queryFields = new Set<String>{ 'Id', 'Name' };
        Map<String, String> labelAliasByFieldPath = new Map<String, String>();
        Integer aliasIndex = 0;
        for (Schema.FieldSetMember member : members) {
            String path = member.getFieldPath();
            Schema.DisplayType fieldType = member.getType();
            if (fieldType == Schema.DisplayType.PICKLIST ||
                fieldType == Schema.DisplayType.MULTIPICKLIST) {
                String alias = 'picklistLabel' + aliasIndex;
                aliasIndex++;
                labelAliasByFieldPath.put(path, alias);
                queryFields.add('toLabel(' + path + ') ' + alias);
            } else {
                queryFields.add(path);
            }
        }

        String query = 'SELECT ' + String.join(new List<String>(queryFields), ', ') +
            ' FROM Account WHERE Id = :accountId WITH SECURITY_ENFORCED LIMIT 1';
        List<Account> results;
        try {
            results = Database.query(query);
        } catch (Exception e) {
            hasError = true;
            errorMessage = 'Unable to retrieve Account fields: ' + e.getMessage();
            return;
        }
        if (results.isEmpty()) {
            hasError = true;
            errorMessage = 'Account not found or you do not have access.';
            return;
        }

        Account acc = results[0];
        accountName = acc.Name;

        // Force browser to download the PDF instead of displaying it inline
        String safeName = (accountName != null ? accountName.replaceAll('[^a-zA-Z0-9 _-]', '') : 'Account');
        Apexpages.currentPage().getHeaders().put(
            'Content-Disposition', 'attachment; filename="' + safeName + '_Export.pdf"'
        );

        for (Schema.FieldSetMember member : members) {
            String path = member.getFieldPath();
            String alias = labelAliasByFieldPath.get(path);
            Object rawValue = alias != null ? acc.get(alias) : getValueByPath(acc, path);
            fieldRows.add(new FieldRow(member.getLabel(), formatValue(rawValue, member.getType())));
        }
    }

    private static Object getValueByPath(SObject record, String path) {
        List<String> parts = path.split('\\.');
        SObject current = record;
        for (Integer i = 0; i < parts.size() - 1; i++) {
            current = current == null ? null : current.getSObject(parts[i]);
        }
        return current == null ? null : current.get(parts[parts.size() - 1]);
    }

    private static String formatValue(Object rawValue, Schema.DisplayType dt) {
        if (rawValue == null) {
            return '';
        }
        if (dt == Schema.DisplayType.BOOLEAN) {
            return ((Boolean) rawValue) ? 'Yes' : 'No';
        }
        return String.valueOf(rawValue);
    }

    public class FieldRow {
        public String label { get; private set; }
        public String value { get; private set; }
        public FieldRow(String label, String value) {
            this.label = label;
            this.value = value;
        }
    }
}