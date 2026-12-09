/*
customer update API : AccountInt.updateAccountData
*/
@RestResource(urlMapping='/Account/*')
global class AccountInt {
   /* @HttpGet
    global static List<Account> getOrder(){
        RestRequest req = RestContext.request;
        String AccountIds = req.params.get('Accounts');
        
        List<String> accList = AccountIds.split(',');
        return [select id, Name from Account where Id in :accList];
        
    }*/
   /* @HttpPost
    global static void createAccount() {
        try {
            // Parse the request body
            RestRequest req = RestContext.request;
            RestResponse res = RestContext.response;
            
            // Deserialize the request body into a map
            Map<String, Object> requestBody = (Map<String, Object>) JSON.deserializeUntyped(req.requestBody.toString());
            
            // Validate the input
            if (requestBody == null || requestBody.isEmpty()) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Request body cannot be empty.');
                return;
            }
            else if(!requestBody.containsKey('NAME_ORG1')){
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: Account Name is required in the request body.');
                return;
            }
            
            // Check if RecordType is provided
            String recordTypeName = (String) requestBody.get('ACC_TYPE');
            if (String.isBlank(recordTypeName)) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: RecordTypeName is required.');
                return;
            }
            
            // Query the RecordTypeId for the Account object based on the provided name
            RecordType recordType = [
                SELECT Id 
                FROM RecordType 
                WHERE SObjectType = 'Account' AND DeveloperName = :recordTypeName
                LIMIT 1
            ];
            
            // Create a new Account record
            Account newAccount = new Account();
            newAccount.RecordTypeId = recordType.Id;
            
            // Remove RecordTypeName from fields to avoid setting it on the Account object
            requestBody.remove('ACC_TYPE');
            
            map<string, string> accountFieldMap = new map<string, string>();
            for (FieldsMapping__c accountFieldMapping : [select Id, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c from FieldsMapping__c where Salesforce_Object__c = 'Account']){
                accountFieldMap.put(accountFieldMapping.SAP_Api_Name__c, accountFieldMapping.Salesforce_API_Name__c);
            }
            
            // Set other fields dynamically
            for (String key : requestBody.keySet()) {
                if (accountFieldMap.containsKey(key)) {
                    newAccount.put(accountFieldMap.get(key), requestBody.get(key));
                } else {
                    res.statusCode = 400;
                    res.responseBody = Blob.valueOf('Error: Field ' + key + ' does not exist on Account.');
                    return;
                }
            }
            
            // Insert the new Account record
            insert newAccount;
            
            // Set the response with the new Account ID
            res.statusCode = 201; // HTTP 201 Created
            res.responseBody = Blob.valueOf('Account record created successfully with ID: ' + newAccount.Id);
            
        } catch (QueryException qe) {
            RestContext.response.statusCode = 400;
            RestContext.response.responseBody = Blob.valueOf('Error: Invalid RecordTypeName provided.');
        } catch (DmlException dmlEx) {
            RestContext.response.statusCode = 400;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + dmlEx.getMessage());
        } catch (Exception e) {
            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + e.getMessage());
        }
    }*/
    private static final List<String> MAPPED_OBJECTS = new List<String>{ 'Account', 'Sales_Area__c', 'Partner_Function__c', 'Company_Code_Detail__c', 'Credit_Management_Detail__c', 'Tax_Information__c' };
    // Business keys used to match SAP child rows to existing records (no external IDs on these objects)
    private static final List<String> SALES_AREA_KEYS = new List<String>{ 'Sales_Org__c', 'Distribution_Channel__c', 'Division__c' };
    private static final List<String> COMPANY_CODE_KEYS = new List<String>{ 'Company_Code__c' };
    private static final List<String> CREDIT_INFO_KEYS = new List<String>{ 'Credit_Segment__c' };
    private static final List<String> TAX_INFO_KEYS = new List<String>{ 'Tax_Information_Category__c' };

    @HttpPatch
    global static void updateAccountData(){
        Savepoint sp = null;
        try {
           IntgMsg__c intMsg = new IntgMsg__c(); 
            
            // Parse the request body
            RestRequest req = RestContext.request;
            RestResponse res = RestContext.response;
            Map<String, Object> extView = new Map<String, Object>();
            List<Object> extList = new List<Object>();
            
            // Deserialize the request body
            
            skippedKeys = new Set<String>();
            invalidValues = new Set<String>();
            truncatedKeys = new Set<String>();
            Map<String, Object> requestBody = normalizeRequest((Map<String, Object>) JSON.deserializeUntyped(req.requestBody.toString()));
            System.debug('response requestBudy'+requestBody);
            // Validate the input
            if (requestBody == null || requestBody.get('CUSTOMER_CODE') == null || String.isBlank(String.valueOf(requestBody.get('CUSTOMER_CODE')))) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: CUSTOMER_CODE/SAP Code is required in the request body.');
                
                //log integration msg
               	intMsg =  IntegrationLogger.logIntegration(null,null,res.responseBody.toString(),'Sync',true,false,'AccountInt',false,'Account',null,'Blank',null);
                return;
            }
            
            //log integration msg
            intMsg =  IntegrationLogger.logIntegration(null,redactFiles(req.requestBody.toString()),null,'Sync',true,false,'AccountInt',false,'Account',null,'In Progress',null);
            intMsg.APIStatus__c = 'Success';
            intMsg.status__c = 'Processed';
            
            String SAPcode = (String) requestBody.get('CUSTOMER_CODE');
            system.debug('CUSTOMER_CODE=='+SAPcode);
            
            // Query the existing Account record
            Account acc = [SELECT Id, Country__c FROM Account WHERE AccountNumber = :SAPcode LIMIT 1];
            //Account acc = [SELECT Id, OwnerId, Owner.Email FROM Account WHERE AccountNumber = :SAPcode LIMIT 1];    //Updated for Owner Email update
            /*if (requestBody.containsKey('Account_Owner_Email_Id')) {
            	String ownerEmail = (String) requestBody.get('Account_Owner_Email_Id');
                If(ownerEmail != null && ownerEmail != '' && ownerEmail != acc.Owner.Email){
                    updateOwnerEmail(acc.OwnerId, ownerEmail);
                    requestBody.remove('Account_Owner_Email_Id');
                    System.debug('Inside If owner email');
                }
                System.debug('Inside owner email');
            }*/
            // Remove the ID from fields to update
            requestBody.remove('CUSTOMER_CODE');
            requestBody.remove('ACC_TYPE');
            //requestBody.remove('BP_GROUP');
            //requestBody.remove('COUNTRY');
            //requestBody.remove('REGION');
            // Files are handled separately, not through the FieldsMapping__c table
            List<Object> attachmentList = removeList(requestBody, new List<String>{ 'ATTACHMENTS' });
            // Child lists are upserted on their own objects after the Account update (CPI sends SalesAreas etc.)
            List<Object> salesAreaList = removeList(requestBody, new List<String>{ 'SALES_AREAS', 'SALESAREAS' });
            List<Object> companyCodeList = removeList(requestBody, new List<String>{ 'COMPANY_CODES', 'COMPANYCODES' });
            List<Object> creditInfoList = removeList(requestBody, new List<String>{ 'CREDIT_INFOS', 'CREDITINFOS' });
            List<Object> taxDetailList = removeList(requestBody, new List<String>{ 'TAX_DETAILS', 'TAXDETAILS' });
            System.debug('requestBody: '+requestBody);
            // Check if there are fields to update (an attachments-only or child-only payload is valid)
            if (requestBody.isEmpty() && isEmptyList(attachmentList) && isEmptyList(salesAreaList)
                && isEmptyList(companyCodeList) && isEmptyList(creditInfoList) && isEmptyList(taxDetailList)) {
                res.statusCode = 400;
                res.responseBody = Blob.valueOf('Error: No fields provided to update.');
                
                intMsg.APIStatus__c = 'Failure';
            	intMsg.status__c = 'Exception';
                intMsg.Resp__c = res.responseBody.toString();
                
                //update integration log
            	integrationLogger.updateIntegrationLog(intMsg);
                return;
            }
            Map<String, Map<String, FieldsMapping__c>> mappingsByObject = new Map<String, Map<String, FieldsMapping__c>>();
            for (FieldsMapping__c fm : [select Id, Salesforce_API_Name__c, SAP_Api_Name__c, Salesforce_Object__c, Data_Type__c from FieldsMapping__c
                                        where Salesforce_Object__c IN :MAPPED_OBJECTS and isActive__c = true]){
                if (!mappingsByObject.containsKey(fm.Salesforce_Object__c)) {
                    mappingsByObject.put(fm.Salesforce_Object__c, new Map<String, FieldsMapping__c>());
                }
                mappingsByObject.get(fm.Salesforce_Object__c).put(fm.SAP_Api_Name__c, fm);
            }
            Map<String, FieldsMapping__c> accountMappings = mappingsFor(mappingsByObject, 'Account');
            map<string, string> accountFieldMap = new map<string, string>();
            for (FieldsMapping__c accFieldsMapping : accountMappings.values()){
                accountFieldMap.put(accFieldsMapping.SAP_Api_Name__c, accFieldsMapping.Salesforce_API_Name__c);
            }
            system.debug('accountFieldMap==='+accountFieldMap);
            // Update the fields dynamically
            for (String key : requestBody.keySet()) {
                system.debug('key==='+key);
                // A mapping whose target field no longer exists is skipped (and reported), not fatal; EXT_VIEW is still parsed for its inner fields
                if (accountFieldMap.containsKey(key) && (key == 'EXT_VIEW' || !isMissingField('Account', accountFieldMap.get(key), key))) {
                    system.debug('CONTAINS==='+requestBody.get(key));
                    // COUNTRY/REGION map to BillingCountry/BillingState (State & Country picklists).
                    // SAP sends ISO codes (e.g. IN / 06, AU / ACT). Write them to the *Code fields, which always
                    // accept ISO codes; BillingCountry/BillingState only accept the picklist integration value,
                    // which is not the ISO code for every country (AU, IL rejected). The UI shows the label.
                    if ((key  == 'COUNTRY' || key == 'REGION') && requestBody.get(key) != '') {
                        String target = accountFieldMap.get(key);
                        String codeVal = String.valueOf(requestBody.get(key));
                        if (target == 'BillingCountry' || target == 'BillingState') {
                            acc.put(target + 'Code', codeVal);
                        }
                        // Region_SAP__c is dependent on Country__c and its values are COUNTRY_REGION (e.g. AU_ACT)
                        else if (key == 'REGION' && target == 'Region_SAP__c') {
                            String ctry = requestBody.get('COUNTRY') != null ? String.valueOf(requestBody.get('COUNTRY')) : '';
                            if (String.isBlank(ctry)) { ctry = acc.Country__c; }
                            if (String.isNotBlank(ctry)) { acc.put(target, ctry + '_' + codeVal); }
                        }
                        else {
                            acc.put(target, codeVal);
                        }
                    }
                    // Central_Block__c is a checkbox: X = blocked, O = unblocked
                    else if(key  == 'CENTRAL_BLOCK' && requestBody.get(key) == 'X'){    //Added for Account Status
                        acc.put(accountFieldMap.get(key), true);
                        acc.put('Accout_Status__c', 'Inactive');
                    }
                    else if(key  == 'CENTRAL_BLOCK' && requestBody.get(key) == 'O'){    //Added for Account Status
                        acc.put(accountFieldMap.get(key), false);
                        acc.put('Accout_Status__c', 'Active');
                    }
                    else if(key  == 'EXT_VIEW' || key == 'PARTNER_LIST'){
                        if (!isMissingField('Account', accountFieldMap.get(key), key)) {
                            acc.put(accountFieldMap.get(key), JSON.serialize(requestBody.get(key)));
                        }
                        If(key  == 'EXT_VIEW'){
                            System.debug('EXT_View: '+requestBody.get(key));
                            extList = toList(requestBody.get(key));
                            If(!isEmptyList(extList)){
                            	extView = upperKeys((Map<String, Object>) extList[0]);
                            }
                        }
                    }/*
                    else if(key  == 'REGION' && string.isNotEmpty(string.valueOf(requestBody.get(key))) ){    //Added for Account region
                        try{
                            Region_Meta_Data__mdt rzn = [select  Label,Mapped_Country__c  from Region_Meta_Data__mdt where DeveloperName =: requestBody.get('Country')+'_'+requestBody.get(key) limit 1]; 
                            acc.put(accountFieldMap.get('REGION'),rzn.label ); 
                            acc.put(accountFieldMap.get('COUNTRY'), rzn.Mapped_Country__c); 
                        }
                        catch(Exception e){
                            system.debug('region mapping in country update failed for + '+ e.getMessage());
                        }
                    }*/
                   /*else if (accountFieldMap.get(key)  == 'Document_Expiry_Date__c' && (requestBody.get(key) != null && requestBody.get(key) !='')) {
                        String expdate = (string) requestBody.get(key);
                        If(expdate != '00000000'){
                            Integer Year = Integer.valueOf(expdate.substring(0, 4));
                            Integer month = Integer.valueOf(expdate.substring(4, 6));
                            Integer day = Integer.valueOf(expdate.substring(6, 8));
                            System.debug('');
                            Date convertedDate = Date.newInstance(year, month, day);
                            acc.put(accountFieldMap.get(key), convertedDate);
                        }
                    }*/
                    else{
                        putMapped(acc, 'Account', key, accountMappings.get(key), requestBody.get(key));
                    }
                } /*else {
res.statusCode = 400;
res.responseBody = Blob.valueOf('Error: Field ' + key + ' does not exist on Account.');
return;
}*/
            }
            for (String key1 : extView.keySet()) {
                if (accountFieldMap.containsKey(key1) && key1 != 'CUSTOMER_CODE' && !isMissingField('Account', accountFieldMap.get(key1), key1)) {
                    System.debug('Key1: '+ Key1);
                    putMapped(acc, 'Account', key1, accountMappings.get(key1), extView.get(key1));
                }
            }
            System.debug('Acc: '+ acc);
            // Account, files and child records succeed or fail together
            sp = Database.setSavepoint();
            // Perform the update
            update acc;
            saveAttachments(acc.Id, attachmentList);
            Map<String, SObject> salesAreaByKey = upsertChildRecords(acc.Id, salesAreaList, 'Sales_Area__c', SALES_AREA_KEYS, mappingsFor(mappingsByObject, 'Sales_Area__c'));
            upsertPartnerFunctions(salesAreaByKey, salesAreaList, mappingsFor(mappingsByObject, 'Sales_Area__c'), mappingsFor(mappingsByObject, 'Partner_Function__c'));
            upsertChildRecords(acc.Id, companyCodeList, 'Company_Code_Detail__c', COMPANY_CODE_KEYS, mappingsFor(mappingsByObject, 'Company_Code_Detail__c'));
            upsertChildRecords(acc.Id, creditInfoList, 'Credit_Management_Detail__c', CREDIT_INFO_KEYS, mappingsFor(mappingsByObject, 'Credit_Management_Detail__c'));
            // Prefer TAXNUMXL over TAXNUM when present
            if (!isEmptyList(taxDetailList)) {
                for (Object o : taxDetailList) {
                    Map<String, Object> row = (Map<String, Object>) o;
                    Object taxnumxl = row.containsKey('TAXNUMXL') ? row.get('TAXNUMXL')
                                    : (row.containsKey('taxnumxl') ? row.get('taxnumxl') : null);
                    if (taxnumxl != null && String.isNotBlank(String.valueOf(taxnumxl))) {
                        row.put('TAXNUM', taxnumxl);
                    }
                }
            }
            Map<String, SObject> taxRecordsByKey = upsertChildRecords(acc.Id, taxDetailList, 'Tax_Information__c', TAX_INFO_KEYS, mappingsFor(mappingsByObject, 'Tax_Information__c'));
            deleteStaleTaxInformation(acc.Id, taxRecordsByKey);

            // Set the response
            res.statusCode = 200;
            String okMessage = 'Account record updated successfully.';
            if (!skippedKeys.isEmpty()) {
                okMessage += ' Skipped unmapped fields: ' + String.join(new List<String>(skippedKeys), ', ');
            }
            if (!invalidValues.isEmpty()) {
                okMessage += ' Skipped invalid values: ' + String.join(new List<String>(invalidValues), ', ');
            }
            if (!truncatedKeys.isEmpty()) {
                okMessage += ' Truncated: ' + String.join(new List<String>(truncatedKeys), ', ');
            }
            res.responseBody = Blob.valueOf(okMessage);
            
             //update integration log
             intMsg.Resp__c = res.responseBody.toString();
            integrationLogger.updateIntegrationLog(intMsg);
        } catch (QueryException qe) {
            if (sp != null) { Database.rollback(sp); }
             ExceptionLogger.logException(qe);
            
            RestContext.response.statusCode = 404;
            RestContext.response.responseBody = Blob.valueOf('Error: Account record not found.');
            
            //log integration msg
            IntegrationLogger.logIntegration(null,redactFiles(RestContext.request.requestBody.toString()),RestContext.response.responseBody.toString(),'Sync',true,false,'AccountInt',true,'Account',null,'Exception','Failure');

        } catch (Exception e) {
            if (sp != null) { Database.rollback(sp); }
             ExceptionLogger.logException(e);

            RestContext.response.statusCode = 500;
            RestContext.response.responseBody = Blob.valueOf('Error: ' + e.getMessage());
            
            //log integration msg
            IntegrationLogger.logIntegration(null,redactFiles(RestContext.request.requestBody.toString()),RestContext.response.responseBody.toString(),'Sync',true,false,'AccountInt',true,'Account',null,'Exception','Failure');

        }
    }

    public class AttachmentException extends Exception {}
    public class ChildRecordException extends Exception {}

    private static Boolean isEmptyList(List<Object> items) {
        return items == null || items.isEmpty();
    }

    // CPI's XML->JSON conversion wraps the payload in {"root": {...}} and keeps XML tag case (Central_Block);
    // unwrap it and upper-case the top-level keys so they match FieldsMapping__c.SAP_Api_Name__c
    private static Map<String, Object> normalizeRequest(Map<String, Object> body) {
        if (body == null) { return null; }
        if (body.size() == 1) {
            String onlyKey = new List<String>(body.keySet())[0];
            if (onlyKey.equalsIgnoreCase('root') && body.get(onlyKey) instanceof Map<String, Object>) {
                body = (Map<String, Object>) body.get(onlyKey);
            }
        }
        return upperKeys(body);
    }

    private static Map<String, Object> upperKeys(Map<String, Object> source) {
        Map<String, Object> result = new Map<String, Object>();
        for (String key : source.keySet()) {
            result.put(key.toUpperCase(), source.get(key));
        }
        return result;
    }

    // XML->JSON gives "" for an empty list, a single object for a one-row list,
    // and sometimes a wrapper object around the rows ({"item": [...]}); return them all as a list
    private static List<Object> toList(Object value) {
        if (value == null || (value instanceof String && String.isBlank((String) value))) { return null; }
        if (value instanceof List<Object>) { return (List<Object>) value; }
        if (value instanceof Map<String, Object>) {
            Map<String, Object> m = (Map<String, Object>) value;
            if (m.size() == 1) {
                Object onlyValue = m.values()[0];
                if (onlyValue instanceof List<Object> || onlyValue instanceof Map<String, Object>) { return toList(onlyValue); }
            }
            return new List<Object>{ m };
        }
        return null;
    }

    // Removes every alias key from body; returns the first non-empty list found
    private static List<Object> removeList(Map<String, Object> body, List<String> keys) {
        List<Object> items;
        for (String key : keys) {
            List<Object> found = toList(body.remove(key));
            if (isEmptyList(items)) { items = found; }
        }
        return items;
    }

    private static Map<String, Map<String, Schema.SObjectField>> fieldsByObject = new Map<String, Map<String, Schema.SObjectField>>();

    // SAP keys whose active FieldsMapping__c row points at a field that does not exist on the target object (reset per request)
    private static Set<String> skippedKeys = new Set<String>();

    // SAP keys whose value was not written because it is blank for a required target or not an active value of a restricted picklist (reset per request)
    private static Set<String> invalidValues = new Set<String>();

    // SAP keys of the customer-text fields that were cut to the field length (reset per request)
    private static Set<String> truncatedKeys = new Set<String>();

    // Customer free-text fields on Sales_Area__c that may be truncated; no other field is ever truncated
    private static final Set<String> TRUNCATABLE_SALES_AREA_FIELDS = new Set<String>{
        'shipping_instructions__c', 'selection_for_shipping__c', 'shipping_mark__c', 'notify_party__c', 'marketing_notes__c',
        'product_proposal_items__c', 'additional_terms__c', 'printed_doc_notes_external__c', 'header_note_1__c'
    };

    private static Map<String, Set<String>> activePicklistValues = new Map<String, Set<String>>();

    // True (and records the SAP key) when the mapped Salesforce field is not in the object's describe
    private static Boolean isMissingField(String objectName, String apiName, String sapKey) {
        if (!fieldsByObject.containsKey(objectName)) {
            fieldsByObject.put(objectName, Schema.describeSObjects(new List<String>{ objectName })[0].fields.getMap());
        }
        if (apiName != null && fieldsByObject.get(objectName).containsKey(apiName)) { return false; }
        skippedKeys.add(sapKey);
        return true;
    }

    // The target field's real type wins over Data_Type__c, so a stale mapping (e.g. Decimal on a Text field) can't break the sync;
    // SAP '' / '0' / 'X' then fit number, date and checkbox fields, and text fields always get a String
    private static Object fieldValue(String objectName, FieldsMapping__c fm, Object val) {
        String dataType = fm.Data_Type__c;
        if (!fieldsByObject.containsKey(objectName)) {
            fieldsByObject.put(objectName, Schema.describeSObjects(new List<String>{ objectName })[0].fields.getMap());
        }
        Schema.SObjectField field = fieldsByObject.get(objectName).get(fm.Salesforce_API_Name__c);
        if (field != null) {
            switch on field.getDescribe().getType() {
                when DATE { dataType = 'Date'; }
                when DOUBLE, CURRENCY, PERCENT { dataType = 'Decimal'; }
                when BOOLEAN { dataType = 'Boolean'; }
                when STRING, TEXTAREA, PICKLIST, MULTIPICKLIST, EMAIL, PHONE, URL {
                    // SAP pads some numbers with spaces ("        0")
                    return val == null ? null : String.valueOf(val).trim();
                }
            }
        }
        return convertValue(val, dataType);
    }

    private static Boolean isBlankValue(Object val) {
        return val == null || (val instanceof String && String.isBlank((String) val));
    }

    // Writes the converted SAP value unless the target cannot take it: blank for CurrencyIsoCode / a non-nillable field,
    // or a value that is not an active value of a restricted picklist. Skips are reported in the response (200).
    // Callers have already checked the target field exists (isMissingField).
    private static void putMapped(SObject rec, String objectName, String sapKey, FieldsMapping__c fm, Object raw) {
        String apiName = fm.Salesforce_API_Name__c;
        Object val = fieldValue(objectName, fm, raw);
        Schema.DescribeFieldResult d = fieldsByObject.get(objectName).get(apiName).getDescribe();
        Boolean isCurrency = apiName.equalsIgnoreCase('CurrencyIsoCode');
        if (isBlankValue(val)) {
            if (isCurrency || !d.isNillable()) {
                skippedKeys.add(sapKey);
                return;
            }
        } else if (val instanceof String) {
            String text = (String) val;
            Schema.DisplayType t = d.getType();
            if (isCurrency || (d.isRestrictedPicklist() && (t == Schema.DisplayType.PICKLIST || t == Schema.DisplayType.MULTIPICKLIST))) {
                String cacheKey = (objectName + '.' + apiName).toLowerCase();
                if (!activePicklistValues.containsKey(cacheKey)) {
                    Set<String> active = new Set<String>();
                    for (Schema.PicklistEntry pe : d.getPicklistValues()) {
                        if (pe.isActive()) { active.add(pe.getValue()); }
                    }
                    activePicklistValues.put(cacheKey, active);
                }
                Set<String> allowed = activePicklistValues.get(cacheKey);
                List<String> parts = t == Schema.DisplayType.MULTIPICKLIST ? text.split(';') : new List<String>{ text };
                for (String part : parts) {
                    if (!allowed.contains(part)) {
                        invalidValues.add(sapKey + '=' + text);
                        return;
                    }
                }
            } else if (objectName == 'Sales_Area__c' && TRUNCATABLE_SALES_AREA_FIELDS.contains(apiName.toLowerCase())
                       && d.getLength() > 0 && text.length() > d.getLength()) {
                val = text.left(d.getLength());
                truncatedKeys.add(sapKey);
            }
        }
        rec.put(apiName, val);
    }

    private static Map<String, FieldsMapping__c> mappingsFor(Map<String, Map<String, FieldsMapping__c>> mappingsByObject, String objectName) {
        return mappingsByObject.containsKey(objectName) ? mappingsByObject.get(objectName) : new Map<String, FieldsMapping__c>();
    }

    // Converts a JSON value using FieldsMapping__c.Data_Type__c; blank keeps the value as sent
    private static Object convertValue(Object val, String dataType) {
        if (val == null || String.isBlank(dataType)) { return val; }
        String s = String.valueOf(val).trim();
        switch on dataType {
            when 'Date' {
                if (String.isBlank(s) || s == '00000000') { return null; }
                // SAP sends YYYYMMDD; also accept YYYY-MM-DD
                if (s.length() == 8 && s.isNumeric()) {
                    return Date.newInstance(Integer.valueOf(s.left(4)), Integer.valueOf(s.mid(4, 2)), Integer.valueOf(s.right(2)));
                }
                return Date.valueOf(s);
            }
            when 'Decimal' {
                return String.isBlank(s) ? null : Decimal.valueOf(s);
            }
            when 'Boolean' {
                return s == 'X' || s.equalsIgnoreCase('true');
            }
            when else {
                return val;
            }
        }
    }

    private static SObject mapRow(String objectName, Map<String, Object> row, Map<String, FieldsMapping__c> mappings) {
        SObject rec = (SObject) Type.forName(objectName).newInstance();
        row = upperKeys(row);
        for (String key : row.keySet()) {
            if (mappings.containsKey(key) && !isMissingField(objectName, mappings.get(key).Salesforce_API_Name__c, key)) {
                putMapped(rec, objectName, key, mappings.get(key), row.get(key));
            }
        }
        return rec;
    }

    // Returns null when any key field is blank
    private static String buildKey(SObject rec, List<String> keyFields) {
        List<String> parts = new List<String>();
        for (String f : keyFields) {
            Object v = rec.get(f);
            if (v == null || String.isBlank(String.valueOf(v))) { return null; }
            parts.add(String.valueOf(v).toLowerCase());
        }
        return String.join(parts, '|');
    }

    // Matches SAP rows to the Account's child records on keyFields: updates matches, inserts the rest.
    // Returns the saved records by business key.
    private static Map<String, SObject> upsertChildRecords(Id accountId, List<Object> rows, String objectName,
                                                           List<String> keyFields, Map<String, FieldsMapping__c> mappings) {
        Map<String, SObject> recordByKey = new Map<String, SObject>();
        if (isEmptyList(rows)) { return recordByKey; }

        Map<String, Id> existingIdByKey = new Map<String, Id>();
        String soql = 'SELECT Id, ' + String.join(keyFields, ', ') + ' FROM ' + objectName + ' WHERE Account__c = :accountId';
        for (SObject existing : Database.query(soql)) {
            existingIdByKey.put(buildKey(existing, keyFields), existing.Id);
        }

        List<SObject> toInsert = new List<SObject>();
        List<SObject> toUpdate = new List<SObject>();
        for (Object o : rows) {
            SObject rec = mapRow(objectName, (Map<String, Object>) o, mappings);
            String key = buildKey(rec, keyFields);
            if (key == null) {
                throw new ChildRecordException(objectName + ': ' + String.join(keyFields, ', ') + ' required in every row.');
            }
            if (recordByKey.containsKey(key)) {
                throw new ChildRecordException(objectName + ': duplicate row for ' + key);
            }
            if (existingIdByKey.containsKey(key)) {
                rec.put('Id', existingIdByKey.get(key));
                toUpdate.add(rec);
            } else {
                rec.put('Account__c', accountId);
                toInsert.add(rec);
            }
            recordByKey.put(key, rec);
        }
        update toUpdate;
        insert toInsert;
        return recordByKey;
    }

    // Deletes Tax_Information__c records on the Account that were not in the SAP payload.
    // Only called when SAP sends a non-empty TAX_DETAILS list; an omitted list leaves existing records untouched.
    private static void deleteStaleTaxInformation(Id accountId, Map<String, SObject> keptByKey) {
        if (keptByKey == null || keptByKey.isEmpty()) { return; }
        Set<Id> keepIds = new Set<Id>();
        for (SObject rec : keptByKey.values()) {
            if (rec.Id != null) { keepIds.add(rec.Id); }
        }
        List<Tax_Information__c> toDelete = [
            SELECT Id FROM Tax_Information__c
            WHERE Account__c = :accountId AND Id NOT IN :keepIds
        ];
        if (!toDelete.isEmpty()) {
            delete toDelete;
        }
    }

    // Adds the PARTNER_FUNCTIONS of each Sales Area row that are not on the Sales Area yet.
    // A partner is identified by Sales Area + Partner Function + Business Partner; the partner Account is found by its SAP code.
    private static void upsertPartnerFunctions(Map<String, SObject> salesAreaByKey, List<Object> salesAreaRows,
                                               Map<String, FieldsMapping__c> salesAreaMappings, Map<String, FieldsMapping__c> partnerMappings) {
        if (isEmptyList(salesAreaRows)) { return; }

        List<Partner_Function__c> candidates = new List<Partner_Function__c>();
        List<String> sapCodes = new List<String>();   // same index as candidates
        for (Object o : salesAreaRows) {
            Map<String, Object> row = upperKeys((Map<String, Object>) o);
            // CPI sends PartnerFunctions
            List<Object> partnerRows = toList(row.containsKey('PARTNER_FUNCTIONS') ? row.get('PARTNER_FUNCTIONS') : row.get('PARTNERFUNCTIONS'));
            if (isEmptyList(partnerRows)) { continue; }
            Id salesAreaId = salesAreaByKey.get(buildKey(mapRow('Sales_Area__c', row, salesAreaMappings), SALES_AREA_KEYS)).Id;
            for (Object p : partnerRows) {
                Map<String, Object> partnerRow = upperKeys((Map<String, Object>) p);
                Partner_Function__c pf = (Partner_Function__c) mapRow('Partner_Function__c', partnerRow, partnerMappings);
                String sapCode = partnerRow.get('BUSINESS_PARTNER_SAP_CODE') != null ? String.valueOf(partnerRow.get('BUSINESS_PARTNER_SAP_CODE')) : null;
                if (String.isBlank(pf.Partner_Function__c) || String.isBlank(sapCode)) {
                    throw new ChildRecordException('Partner_Function__c: PARTNER_FUNCTION and BUSINESS_PARTNER_SAP_CODE required in every row.');
                }
                pf.Sales_Area__c = salesAreaId;
                candidates.add(pf);
                sapCodes.add(sapCode);
            }
        }
        if (candidates.isEmpty()) { return; }

        Map<String, Id> accountIdBySapCode = new Map<String, Id>();
        for (Account a : [SELECT Id, AccountNumber FROM Account WHERE AccountNumber IN :sapCodes]) {
            accountIdBySapCode.put(a.AccountNumber, a.Id);
        }
        Set<String> existingKeys = new Set<String>();
        for (Partner_Function__c existing : [SELECT Sales_Area__c, Partner_Function__c, Business_Partner__c FROM Partner_Function__c
                                             WHERE Sales_Area__c IN :salesAreaByKey.values()]) {
            existingKeys.add(existing.Sales_Area__c + '|' + existing.Partner_Function__c + '|' + existing.Business_Partner__c);
        }

        List<Partner_Function__c> toInsert = new List<Partner_Function__c>();
        for (Integer i = 0; i < candidates.size(); i++) {
            Partner_Function__c pf = candidates[i];
            String sapCode = sapCodes[i];
            if (!accountIdBySapCode.containsKey(sapCode)) {
                throw new ChildRecordException('Partner_Function__c: no Account with SAP code ' + sapCode);
            }
            pf.Business_Partner__c = accountIdBySapCode.get(sapCode);
            String key = pf.Sales_Area__c + '|' + pf.Partner_Function__c + '|' + pf.Business_Partner__c;
            if (existingKeys.add(key)) {
                toInsert.add(pf);
            }
        }
        insert toInsert;
    }

    // Saves SAP-sent files (File_Name, File_Base64, File_Type) as Salesforce Files on the Account.
    // Same file name already on the Account -> new version of that file, otherwise a new file.
    private static void saveAttachments(Id accountId, List<Object> files) {
        if (files == null || files.isEmpty()) { return; }

        Set<String> allowedTypes = new Set<String>{ 'pdf', 'xlsx', 'docx', 'pptx' };

        Map<String, Id> docIdByTitle = new Map<String, Id>();
        for (ContentDocumentLink link : [
                SELECT ContentDocumentId, ContentDocument.Title
                FROM ContentDocumentLink
                WHERE LinkedEntityId = :accountId]) {
            docIdByTitle.put(link.ContentDocument.Title, link.ContentDocumentId);
        }

        List<ContentVersion> toInsert = new List<ContentVersion>();
        for (Object o : files) {
            Map<String, Object> f = (Map<String, Object>) o;
            String name = (String) f.get('File_Name');
            String b64  = (String) f.get('File_Base64');
            String fileType = f.get('File_Type') != null ? ((String) f.get('File_Type')).toLowerCase() : '';

            if (String.isBlank(name) || String.isBlank(b64) || !allowedTypes.contains(fileType)) {
                throw new AttachmentException('Invalid attachment: ' + name);
            }

            ContentVersion cv = new ContentVersion();
            cv.Title        = name;
            cv.PathOnClient = name + '.' + fileType;
            cv.VersionData  = EncodingUtil.base64Decode(b64);
            if (docIdByTitle.containsKey(name)) {
                cv.ContentDocumentId = docIdByTitle.get(name);
            } else {
                cv.FirstPublishLocationId = accountId;
            }
            toInsert.add(cv);
        }
        insert toInsert;
    }

    // Keeps Base64 file content out of the IntgMsg__c request log
    private static String redactFiles(String raw) {
        if (raw == null || !raw.contains('File_Base64')) { return raw; }
        try {
            Map<String, Object> body = normalizeRequest((Map<String, Object>) JSON.deserializeUntyped(raw));
            List<Object> redacted = new List<Object>();
            for (Object o : toList(body.get('ATTACHMENTS'))) {
                Map<String, Object> f = new Map<String, Object>((Map<String, Object>) o);
                f.put('File_Base64', '[omitted]');
                redacted.add(f);
            }
            body.put('ATTACHMENTS', redacted);
            return JSON.serialize(body);
        } catch (Exception e) {
            return '[request body omitted: contains file data]';
        }
    }
    /*public static void updateOwnerEmail(Id userId, String email){
        User accOwner = new User();
        accOwner.Id = userId;
        accOwner.Email = email;
        Update accOwner;
    }*/
}