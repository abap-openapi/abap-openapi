CLASS zcl_oapi_parser DEFINITION PUBLIC.
  PUBLIC SECTION.
    METHODS parse
      IMPORTING
        iv_json          TYPE string
      RETURNING
        VALUE(rs_schema) TYPE zif_oapi_specification_v3=>ty_specification.

  PRIVATE SECTION.
    DATA mo_json TYPE REF TO zcl_oapi_json.

    METHODS parse_operations
      IMPORTING it_schemas           TYPE zif_oapi_specification_v3=>ty_schemas
      RETURNING VALUE(rt_operations) TYPE zif_oapi_specification_v3=>ty_operations.

    METHODS parse_servers
      RETURNING VALUE(rt_servers) TYPE zif_oapi_specification_v3=>ty_servers.

    METHODS parse_parameters
      IMPORTING iv_prefix            TYPE string
      RETURNING VALUE(rt_parameters) TYPE zif_oapi_specification_v3=>ty_parameters.

    METHODS parse_parameters_ref
      IMPORTING iv_prefix            TYPE string
      RETURNING VALUE(rt_parameters) TYPE string_table.

    METHODS parse_operation_responses
      IMPORTING iv_prefix           TYPE string
      RETURNING VALUE(rt_responses) TYPE zif_oapi_specification_v3=>ty_operation_responses.

    METHODS parse_media_types
      IMPORTING iv_prefix             TYPE string
      RETURNING VALUE(rt_media_types) TYPE zif_oapi_specification_v3=>ty_media_types.

    METHODS parse_components
      RETURNING VALUE(rs_components) TYPE zif_oapi_specification_v3=>ty_components.

    METHODS parse_schema
      IMPORTING iv_prefix        TYPE string
      RETURNING VALUE(ri_schema) TYPE REF TO zif_oapi_schema.

    METHODS find_nullable_member
      IMPORTING iv_prefix        TYPE string
      RETURNING VALUE(rv_prefix) TYPE string.

    METHODS parse_schemas
      IMPORTING iv_prefix         TYPE string
      RETURNING VALUE(rt_schemas) TYPE zif_oapi_specification_v3=>ty_schemas.

    METHODS parse_component_responses
      IMPORTING iv_prefix           TYPE string
      RETURNING VALUE(rt_responses) TYPE zif_oapi_specification_v3=>ty_responses.

ENDCLASS.

CLASS zcl_oapi_parser IMPLEMENTATION.

  METHOD parse.

    CREATE OBJECT mo_json EXPORTING iv_json = iv_json.

    rs_schema-openapi = mo_json->value_string( '/openapi' ).
    ASSERT rs_schema-openapi CP '3*'.

    rs_schema-info-title = mo_json->value_string( '/info/title' ).
    rs_schema-info-version = mo_json->value_string( '/info/version' ).
    rs_schema-info-description = mo_json->value_string( '/info/description' ).

    rs_schema-components = parse_components( ).
    rs_schema-operations = parse_operations( rs_schema-components-schemas ).
    rs_schema-servers = parse_servers( ).

  ENDMETHOD.

  METHOD parse_schema.
    DATA lt_strings              TYPE string_table.
    DATA lt_composition_prefixes TYPE string_table.
    DATA lt_composition_members  TYPE string_table.
    DATA lv_string               TYPE string.
    DATA lv_prefix               TYPE string.
    DATA lv_ref                  TYPE string.
    DATA ls_property             TYPE zif_oapi_schema=>ty_property.
    DATA ls_composition_property TYPE zif_oapi_schema=>ty_property.
    DATA lo_names                TYPE REF TO zcl_oapi_abap_name.
    DATA lo_schema_impl          TYPE REF TO zcl_oapi_schema.
    DATA lo_composition          TYPE REF TO zif_oapi_schema.
    DATA lv_nullable             TYPE string.
    DATA lv_default              TYPE string.
    CREATE OBJECT lo_names.

* "X or null" is parsed as X, ABAP has no null
    lv_nullable = find_nullable_member( iv_prefix ).
    IF lv_nullable IS NOT INITIAL.
      lv_ref = mo_json->value_string( lv_nullable && '/$ref' ).
      IF lv_ref IS INITIAL.
        ri_schema = parse_schema( lv_nullable ).
      ELSE.
        REPLACE FIRST OCCURRENCE OF '#/components' IN lv_ref WITH '/components'.
        ri_schema = parse_schema( lv_ref ).
      ENDIF.
      lv_default = mo_json->value_string( iv_prefix && '/default' ).
      IF lv_default IS NOT INITIAL.
        ri_schema->default = lv_default.
      ENDIF.
      RETURN.
    ENDIF.

    CREATE OBJECT ri_schema TYPE zcl_oapi_schema.
    lo_schema_impl ?= ri_schema.
    ri_schema->type = mo_json->value_string( iv_prefix && '/type' ).
    IF ri_schema->type IS INITIAL
        OR mo_json->exists( iv_prefix && '/oneOf' ) = abap_true
        OR mo_json->exists( iv_prefix && '/anyOf' ) = abap_true
        OR mo_json->exists( iv_prefix && '/allOf' ) = abap_true.
      CONCATENATE iv_prefix '/oneOf/' INTO lv_prefix.
      APPEND lv_prefix TO lt_composition_prefixes.
      CONCATENATE iv_prefix '/anyOf/' INTO lv_prefix.
      APPEND lv_prefix TO lt_composition_prefixes.
      CONCATENATE iv_prefix '/allOf/' INTO lv_prefix.
      APPEND lv_prefix TO lt_composition_prefixes.

      LOOP AT lt_composition_prefixes INTO lv_prefix.
        lt_composition_members = mo_json->members( lv_prefix ).
        LOOP AT lt_composition_members INTO lv_string.
          CLEAR lv_ref.
          lv_ref = mo_json->value_string( lv_prefix && lv_string && '/$ref' ).
          IF lv_ref IS INITIAL.
            lo_composition = parse_schema( lv_prefix && lv_string ).
          ELSE.
            REPLACE FIRST OCCURRENCE OF '#/components' IN lv_ref WITH '/components'.
            lo_composition = parse_schema( lv_ref ).
          ENDIF.

          IF lo_composition IS NOT INITIAL.
            ri_schema->type = 'object'.
            LOOP AT lo_composition->properties INTO ls_composition_property.
              READ TABLE ri_schema->properties
                WITH KEY name = ls_composition_property-name
                TRANSPORTING NO FIELDS.
              IF sy-subrc <> 0.
                APPEND ls_composition_property TO ri_schema->properties.
              ENDIF.
            ENDLOOP.
          ENDIF.
        ENDLOOP.
        CLEAR lt_composition_members.
      ENDLOOP.

      IF ri_schema->type IS INITIAL.
        ri_schema->type = 'string'.
        RETURN.
      ENDIF.
    ENDIF.
    ri_schema->format = mo_json->value_string( iv_prefix && '/format' ).
    ri_schema->default = mo_json->value_string( iv_prefix && '/default' ).
    lo_schema_impl->set_json_pattern( mo_json->value_string( iv_prefix && '/pattern' ) ).
    lo_schema_impl->set_json_example( mo_json->value_string( iv_prefix && '/example' ) ).
    ri_schema->max_length = mo_json->value_string( iv_prefix && '/maxLength' ).
    ri_schema->items_ref = mo_json->value_string( iv_prefix && '/items/$ref' ).
    IF ri_schema->type = 'array'
        AND mo_json->exists( iv_prefix && '/items/allOf' ) = abap_true
        AND lines( mo_json->members( iv_prefix && '/items/allOf' ) ) = 1.
* squash single allOf in array type
      ri_schema->items_ref = mo_json->value_string( iv_prefix && '/items/allOf/1/$ref' ).
    ENDIF.
    ri_schema->items_type = mo_json->value_string( iv_prefix && '/items/type' ).
    IF ri_schema->items_ref IS INITIAL.
      ri_schema->items_schema = parse_schema( iv_prefix && '/items' ).
    ENDIF.

    lt_strings = mo_json->members( iv_prefix && '/enum/' ).
    LOOP AT lt_strings INTO lv_string.
      lv_string = mo_json->value_string( iv_prefix && '/enum/' && lv_string ).
      IF lv_string IS NOT INITIAL.
        INSERT lv_string INTO TABLE ri_schema->enum.
      ENDIF.
    ENDLOOP.

    lt_strings = mo_json->members( iv_prefix && '/properties/' ).
    LOOP AT lt_strings INTO lv_string.
      CLEAR ls_property.
      ls_property-name = lv_string.
      ls_property-abap_name = lo_names->to_abap_name( lv_string ).
      lv_prefix = iv_prefix && '/properties/' && zcl_oapi_json=>escape_key( lv_string ).
      ls_property-ref = mo_json->value_string( lv_prefix && '/$ref' ).

      IF ls_property-ref IS INITIAL
          AND mo_json->exists( lv_prefix && '/allOf' ) = abap_true
          AND lines( mo_json->members( lv_prefix && '/allOf' ) ) = 1.
* squash single allOf in object type
        ls_property-ref = mo_json->value_string( lv_prefix && '/allOf/1/$ref' ).
      ENDIF.

      IF ls_property-ref IS INITIAL.
* reference or null, keep the reference
        lv_nullable = find_nullable_member( lv_prefix ).
        IF lv_nullable IS NOT INITIAL.
          ls_property-ref = mo_json->value_string( lv_nullable && '/$ref' ).
        ENDIF.
      ENDIF.

      IF ls_property-ref IS INITIAL.
        ls_property-schema = parse_schema( lv_prefix ).
      ENDIF.

      READ TABLE ri_schema->properties
        WITH KEY name = ls_property-name
        TRANSPORTING NO FIELDS.
      IF sy-subrc <> 0.
        APPEND ls_property TO ri_schema->properties.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD parse_component_responses.

    DATA lt_names    TYPE string_table.
    DATA lv_name     TYPE string.
    DATA lv_prefix   TYPE string.
    DATA ls_response LIKE LINE OF rt_responses.

    lt_names = mo_json->members( iv_prefix ).
    LOOP AT lt_names INTO lv_name.
      CLEAR ls_response.
      ls_response-name = lv_name.
      lv_prefix = iv_prefix && zcl_oapi_json=>escape_key( lv_name ).
      ls_response-description = mo_json->value_string( lv_prefix && '/description' ).
      ls_response-content = parse_media_types( lv_prefix && '/content/' ).
      APPEND ls_response TO rt_responses.
    ENDLOOP.

  ENDMETHOD.

  METHOD parse_components.
    rs_components-parameters = parse_parameters( '/components/parameters/' ).
    rs_components-schemas = parse_schemas( '/components/schemas/' ).
    rs_components-responses = parse_component_responses( '/components/responses/' ).
  ENDMETHOD.

  METHOD parse_schemas.

    DATA lt_names TYPE string_table.
    DATA lv_name TYPE string.
    DATA lv_path TYPE string.
    DATA ls_schema LIKE LINE OF rt_schemas.
    DATA lo_names TYPE REF TO zcl_oapi_abap_name.
    CREATE OBJECT lo_names.

    lt_names = mo_json->members( iv_prefix ).
    LOOP AT lt_names INTO lv_name.
      CLEAR ls_schema.
      lv_path = iv_prefix && zcl_oapi_json=>escape_key( lv_name ).
      ls_schema-name = lv_name.
      ls_schema-description = mo_json->value_string( lv_path && '/description' ).
      ls_schema-abap_name = lo_names->to_abap_name( ls_schema-name ).
      ls_schema-abap_parser_method = lo_names->to_abap_name( |parse_{ ls_schema-abap_name }| ).
      ls_schema-schema = parse_schema( lv_path ).
      APPEND ls_schema TO rt_schemas.
    ENDLOOP.

  ENDMETHOD.

  METHOD parse_servers.

    DATA lt_array TYPE string_table.
    DATA lv_index TYPE string.
    DATA ls_server LIKE LINE OF rt_servers.

    lt_array = mo_json->members( '/servers/' ).
    LOOP AT lt_array INTO lv_index.
      CLEAR ls_server.
      ls_server-url = mo_json->value_string( '/servers/' && lv_index && '/url' ).
      APPEND ls_server TO rt_servers.
    ENDLOOP.

  ENDMETHOD.

  METHOD parse_operations.
    DATA lt_paths TYPE string_table.
    DATA lt_contents TYPE string_table.
    DATA lv_content LIKE LINE OF lt_contents.
    DATA lv_path LIKE LINE OF lt_paths.
    DATA lt_methods TYPE string_table.
    DATA lv_method LIKE LINE OF lt_methods.
    DATA lv_prefix TYPE string.
    DATA ls_operation LIKE LINE OF rt_operations.
    DATA ls_schema LIKE LINE OF it_schemas.
    DATA lo_names TYPE REF TO zcl_oapi_abap_name.
    DATA lt_path_parameters TYPE zif_oapi_specification_v3=>ty_parameters.
    DATA ls_path_parameter LIKE LINE OF lt_path_parameters.
    CREATE OBJECT lo_names.

* methods and types share the same namespace in the generated interface
    LOOP AT it_schemas INTO ls_schema.
      lo_names->add_used( ls_schema-abap_name ).
    ENDLOOP.

    lt_paths = mo_json->members( '/paths/' ).
    LOOP AT lt_paths INTO lv_path.
      CLEAR ls_operation.
      ls_operation-path = lv_path.
      lt_methods = mo_json->members( '/paths/' && zcl_oapi_json=>escape_key( lv_path ) && '/' ).
      LOOP AT lt_methods INTO lv_method.
        IF lv_method <> 'get' AND lv_method <> 'put' AND lv_method <> 'post' AND lv_method <> 'delete'
            AND lv_method <> 'options' AND lv_method <> 'head' AND lv_method <> 'patch' AND lv_method <> 'trace'.
          CONTINUE.
        ENDIF.

        ls_operation-method = lv_method.
        lv_prefix = '/paths/' && zcl_oapi_json=>escape_key( lv_path ) && '/' && zcl_oapi_json=>escape_key( lv_method ).
        ls_operation-summary = mo_json->value_string( lv_prefix && '/summary' ).
        ls_operation-deprecated = mo_json->value_boolean( lv_prefix && '/deprecated' ).
        ls_operation-description = mo_json->value_string( lv_prefix && '/description' ).
        ls_operation-operation_id = mo_json->value_string( lv_prefix && '/operationId' ).
        ls_operation-parameters = parse_parameters( lv_prefix && '/parameters/' ).
        ls_operation-parameters_ref = parse_parameters_ref( lv_prefix && '/parameters/' ).

* parameters on path item level apply to all operations, unless overridden on operation level
        lt_path_parameters = parse_parameters( '/paths/' && zcl_oapi_json=>escape_key( lv_path ) && '/parameters/' ).
        LOOP AT lt_path_parameters INTO ls_path_parameter.
          READ TABLE ls_operation-parameters WITH KEY name = ls_path_parameter-name in = ls_path_parameter-in
            TRANSPORTING NO FIELDS.
          IF sy-subrc <> 0.
            APPEND ls_path_parameter TO ls_operation-parameters.
          ENDIF.
        ENDLOOP.
        APPEND LINES OF parse_parameters_ref( '/paths/' && zcl_oapi_json=>escape_key( lv_path ) && '/parameters/' )
          TO ls_operation-parameters_ref.
        ls_operation-responses = parse_operation_responses( lv_prefix && '/responses/' ).

        ls_operation-abap_name = lo_names->to_abap_name( ls_operation-operation_id ).
        IF ls_operation-abap_name IS INITIAL.
          ls_operation-abap_name = lo_names->to_abap_name( ls_operation-summary ).
        ENDIF.
        IF ls_operation-abap_name IS INITIAL.
          ls_operation-abap_name = lo_names->to_abap_name( lv_path ).
        ENDIF.
        IF ls_operation-abap_name IS INITIAL.
          CONTINUE.
        ENDIF.

        CLEAR ls_operation-request_body.
        lt_contents = mo_json->members( lv_prefix && '/requestBody/content/' ).
        IF lines( lt_contents ) > 0.
          " only one content body currently supported
          READ TABLE lt_contents INTO lv_content INDEX 1.
          ASSERT sy-subrc = 0.

          ls_operation-request_body-type = lv_content.
          lv_content = zcl_oapi_json=>escape_key( lv_content ).
          ls_operation-request_body-schema_ref = mo_json->value_string( lv_prefix && '/requestBody/content/' && lv_content && '/schema/$ref' ).
          IF ls_operation-request_body-schema_ref IS INITIAL AND lines( mo_json->members( lv_prefix && '/requestBody/content/' && lv_content && '/schema/' ) ) > 0.
            ls_operation-request_body-schema = parse_schema( lv_prefix && '/requestBody/content/' && lv_content && '/schema' ).
          ENDIF.
        ENDIF.

        APPEND ls_operation TO rt_operations.
      ENDLOOP.

    ENDLOOP.
  ENDMETHOD.

  METHOD find_nullable_member.
* OpenAPI 3.1 has no "nullable", it is written as anyOf/oneOf with a {"type": "null"} member,
* returns the prefix of the other member when the schema is exactly "X or null"
    DATA lt_compositions TYPE string_table.
    DATA lv_composition  TYPE string.
    DATA lt_members      TYPE string_table.
    DATA lv_member       TYPE string.
    DATA lv_nulls        TYPE i.
    DATA lv_other        TYPE string.

    IF mo_json->exists( iv_prefix && '/type' ) = abap_true.
      RETURN.
    ENDIF.

    APPEND '/anyOf/' TO lt_compositions.
    APPEND '/oneOf/' TO lt_compositions.
    LOOP AT lt_compositions INTO lv_composition.
      lt_members = mo_json->members( iv_prefix && lv_composition ).
      IF lines( lt_members ) <> 2.
        CONTINUE.
      ENDIF.
      CLEAR lv_nulls.
      CLEAR lv_other.
      LOOP AT lt_members INTO lv_member.
        IF mo_json->value_string( iv_prefix && lv_composition && lv_member && '/type' ) = 'null'.
          lv_nulls = lv_nulls + 1.
        ELSE.
          lv_other = iv_prefix && lv_composition && lv_member.
        ENDIF.
      ENDLOOP.
      IF lv_nulls = 1.
        rv_prefix = lv_other.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD parse_parameters.
    DATA lt_members   TYPE string_table.
    DATA lv_member    LIKE LINE OF lt_members.
    DATA ls_parameter LIKE LINE OF rt_parameters.
    DATA lo_names     TYPE REF TO zcl_oapi_abap_name.
    DATA lv_name      TYPE string.
    DATA lv_prefix    TYPE string.

    lt_members = mo_json->members( iv_prefix ).
    LOOP AT lt_members INTO lv_member.
      CLEAR ls_parameter.
      ls_parameter-id = lv_member.
      lv_prefix = iv_prefix && zcl_oapi_json=>escape_key( lv_member ).
      ls_parameter-name = mo_json->value_string( lv_prefix && '/name' ).
      IF ls_parameter-name IS NOT INITIAL.
        ls_parameter-in = mo_json->value_string( lv_prefix && '/in' ).
        ls_parameter-description = mo_json->value_string( lv_prefix && '/description' ).
        ls_parameter-required = mo_json->value_boolean( lv_prefix && '/required' ).
        CREATE OBJECT lo_names. " in this place the names are not connected
        ls_parameter-abap_name = lo_names->to_abap_name( ls_parameter-name ).
        ls_parameter-schema_ref = mo_json->value_string( lv_prefix && '/schema/$ref' ).
        IF ls_parameter-schema_ref IS INITIAL.
          ls_parameter-schema = parse_schema( lv_prefix && '/schema' ).
        ELSE.
          " Fill the schema based on the reference
          lv_name = ls_parameter-schema_ref(1).
          ls_parameter-schema = parse_schema( lv_name ).
        ENDIF.
        APPEND ls_parameter TO rt_parameters.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD parse_parameters_ref.
    DATA lt_members TYPE string_table.
    DATA lv_member LIKE LINE OF lt_members.
    DATA lv_ref TYPE string.

    lt_members = mo_json->members( iv_prefix ).
    LOOP AT lt_members INTO lv_member.
      lv_ref = mo_json->value_string( iv_prefix && zcl_oapi_json=>escape_key( lv_member ) && '/$ref' ).
      IF lv_ref IS NOT INITIAL.
        APPEND lv_ref TO rt_parameters.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD parse_operation_responses.
    DATA lt_members  TYPE string_table.
    DATA lv_member   LIKE LINE OF lt_members.
    DATA lv_prefix   TYPE string.
    DATA ls_response LIKE LINE OF rt_responses.

    lt_members = mo_json->members( iv_prefix ).
    LOOP AT lt_members INTO lv_member.
      CLEAR ls_response.
      ls_response-code = lv_member.
      lv_prefix = iv_prefix && zcl_oapi_json=>escape_key( lv_member ).
      ls_response-description = mo_json->value_string( lv_prefix && '/description' ).
      ls_response-content = parse_media_types( lv_prefix && '/content/' ).
      ls_response-ref = mo_json->value_string( lv_prefix && '/$ref' ).
      APPEND ls_response TO rt_responses.
    ENDLOOP.
  ENDMETHOD.

  METHOD parse_media_types.
    DATA lt_members TYPE string_table.
    DATA lv_member LIKE LINE OF lt_members.
    DATA lv_prefix TYPE string.
    DATA ls_media_type LIKE LINE OF rt_media_types.

    lt_members = mo_json->members( iv_prefix ).
    LOOP AT lt_members INTO lv_member.
      CLEAR ls_media_type.
      ls_media_type-type = lv_member.
      lv_prefix = iv_prefix && zcl_oapi_json=>escape_key( lv_member ).
      ls_media_type-schema_ref = mo_json->value_string( lv_prefix && '/schema/$ref' ).
      IF ls_media_type-schema_ref IS INITIAL
          AND mo_json->exists( lv_prefix && '/schema/allOf' ) = abap_true
          AND lines( mo_json->members( lv_prefix && '/schema/allOf' ) ) = 1.
* squash single allOf in response schema
        ls_media_type-schema_ref = mo_json->value_string( lv_prefix && '/schema/allOf/1/$ref' ).
      ENDIF.
      IF ls_media_type-schema_ref IS INITIAL.
        ls_media_type-schema = parse_schema( lv_prefix && '/schema' ).
      ENDIF.
      APPEND ls_media_type TO rt_media_types.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.
