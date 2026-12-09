public class AccountResponseWrapper {
    public Response Response;
    
    public AccountResponseWrapper(string customerCode,object etReturn) {
        Response response = new Response();
        if (customerCode.length() == 0) {
            // Failure
            response.CUSTOMER_CODE = '';
        } else {
            //Success
            response.CUSTOMER_CODE = customerCode;
        }
        if (etReturn instanceof string) {
            // Success
            string stringEtReturn = (String) etReturn;
                if(stringEtReturn.length() == 0){
                     response.ET_RETURN = null;
                }
        }else if (etReturn instanceof Map<String, Object>) {
            // Failure case: Create an ET_RETURN object from the map.
            // CPI serialises one return row as an object and several rows as an array.
            Map<String, Object> etReturnMap = (Map<String, Object>) etReturn;
            List<Item> items = toItems(etReturnMap.get('item'));
            response.ET_RETURN = items.isEmpty() ? null : new ET_RETURN(items);
        }else if (etReturn instanceof List<Object>) {
            // Failure case: ET_RETURN itself serialised as an array of rows
            List<Item> items = toItems(etReturn);
            response.ET_RETURN = items.isEmpty() ? null : new ET_RETURN(items);
        }
        this.Response = response;
    }

    public class Response {
        public String CUSTOMER_CODE;
        public Object ET_RETURN;
    }

    public class ET_RETURN {
    
        public Item item;
        public List<Item> items;
        public ET_RETURN(Item item){
            this.item = item;
            this.items = new List<Item>{ item };
        }
        public ET_RETURN(List<Item> items){
            this.items = items;
            this.item = items[0];
        }
    }

    // Accepts the untyped "item" node as either a single object or an array of objects
    private static List<Item> toItems(Object itemNode) {
        List<Item> items = new List<Item>();
        if (itemNode instanceof Map<String, Object>) {
            items.add(toItem((Map<String, Object>) itemNode));
        } else if (itemNode instanceof List<Object>) {
            for (Object row : (List<Object>) itemNode) {
                if (row instanceof Map<String, Object>) {
                    items.add(toItem((Map<String, Object>) row));
                }
            }
        }
        return items;
    }

    private static Item toItem(Map<String, Object> itemMap) {
        Item item = new Item();
        item.TYPE = (String) itemMap.get('TYPE');
        item.ID = (String) itemMap.get('ID');
        item.NUMBER1 = (String) itemMap.get('NUMBER');
        item.MESSAGE = (String) itemMap.get('MESSAGE');
        item.LOG_NO = (String) itemMap.get('LOG_NO');
        item.LOG_MSG_NO = (String) itemMap.get('LOG_MSG_NO');
        item.MESSAGE_V1 = (String) itemMap.get('MESSAGE_V1');
        item.MESSAGE_V2 = (String) itemMap.get('MESSAGE_V2');
        item.MESSAGE_V3 = (String) itemMap.get('MESSAGE_V3');
        item.MESSAGE_V4 = (String) itemMap.get('MESSAGE_V4');
        item.PARAMETER = (String) itemMap.get('PARAMETER');
        item.ROW = (String) itemMap.get('ROW');
        item.FIELD = (String) itemMap.get('FIELD');
        item.SYSTEM1 = (String) itemMap.get('SYSTEM');
        return item;
    }

    public class Item {
        public String TYPE;
        public String ID;
        @JsonProperty('NUMBER') public String NUMBER1;
        public String MESSAGE;
        public String LOG_NO;
        public String LOG_MSG_NO;
        public String MESSAGE_V1;
        public String MESSAGE_V2;
        public String MESSAGE_V3;
        public String MESSAGE_V4;
        public String PARAMETER;
        public String ROW;
        public String FIELD;
        @JsonProperty('SYSTEM') public String SYSTEM1;
    }

}