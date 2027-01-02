export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type SignedReportRow = {
  previous_id: string | null
  id: string
  organization_id: string
  session_id: string
  created_by: string
  revision: string
  signer: string
  signed_at: string
  pdf_hash: string
  ink_hash: string
  pdf_size: number
  ink_size: number
  created_at: string
}

export interface Database {
  public: {
    Tables: {
      inspection_assets: {
        Row: {session_id:string;organization_id:string;created_by:string;version:string;payload:Json;backfill_receipt:string|null}
        Insert: {session_id:string;organization_id:string;created_by:string;version:string;payload:Json;backfill_receipt:string|null}
        Update: {version:string;payload:Json}
        Relationships: []
      }
      individual_report_accounts: {
        Row: { pro_customer: string | null; pro_subscription: string | null; pro_synced_at: string | null; preview: boolean; owner_user_id: string; organization_id: string | null; pro_access_until: string | null; created_at: string }
        Insert: { owner_user_id: string; organization_id?: string | null; pro_access_until?: string | null; created_at?: string }
        Update: { pro_customer?: string; pro_subscription?: string | null; pro_synced_at?: string; organization_id?: string | null; pro_access_until?: string | null }
        Relationships: []
      }
      individual_report_completions: {
        Row: { owner_user_id: string; report_id: string; kind: 'free' | 'pro' | 'grandfathered'; source: 'web_session' | 'web_draft' | 'ios_receipt' | 'migration'; completed_at: string }
        Insert: { owner_user_id: string; report_id: string; kind: 'free' | 'pro' | 'grandfathered'; source: 'web_session' | 'web_draft' | 'ios_receipt' | 'migration'; completed_at?: string }
        Update: never
        Relationships: []
      }
      inspection_preferences: {
        Row: { organization_id: string; profile_id: string; revision: string; value: Json }
        Insert: { organization_id: string; profile_id: string; revision: string; value: Json }
        Update: { revision: string; value: Json }
        Relationships: []
      }
      ios_signed_reports: {
        Row: SignedReportRow
        Insert: Omit<SignedReportRow, 'created_at'> & {asset_version?:string|null}
        Update: never
        Relationships: []
      }
      organizations: {
        Row: {
          id: string
          name: string
          industry: string
          stripe_customer_id: string | null
          stripe_subscription_id: string | null
          plan: 'individual' | 'team' | 'shop' | 'enterprise' | null
          subscription_status: string | null
          current_period_end: string | null
          trial_ends_at: string | null
          billing_started_at: string | null
          included_seats: number | null
          additional_seats: number | null
          seat_packs: number | null
          billing_account_id: string | null
          workspace_type: 'team' | 'shop' | 'office' | 'location' | 'matter' | 'general'
          archived_at: string | null
          updated_at: string | null
          created_at: string | null
        }
        Insert: {
          id?: string
          name: string
          industry: string
          stripe_customer_id?: string | null
          stripe_subscription_id?: string | null
          plan?: 'individual' | 'team' | 'shop' | 'enterprise' | null
          subscription_status?: string | null
          current_period_end?: string | null
          trial_ends_at?: string | null
          billing_started_at?: string | null
          included_seats?: number | null
          additional_seats?: number | null
          seat_packs?: number | null
          billing_account_id?: string | null
          workspace_type?: 'team' | 'shop' | 'office' | 'location' | 'matter' | 'general'
          archived_at?: string | null
          updated_at?: string | null
          created_at?: string | null
        }
        Update: {
          id?: string
          name?: string
          industry?: string
          stripe_customer_id?: string | null
          stripe_subscription_id?: string | null
          plan?: 'individual' | 'team' | 'shop' | 'enterprise' | null
          subscription_status?: string | null
          current_period_end?: string | null
          trial_ends_at?: string | null
          billing_started_at?: string | null
          included_seats?: number | null
          additional_seats?: number | null
          seat_packs?: number | null
          billing_account_id?: string | null
          workspace_type?: 'team' | 'shop' | 'office' | 'location' | 'matter' | 'general'
          archived_at?: string | null
          updated_at?: string | null
          created_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'organizations_billing_account_id_fkey'
            columns: ['billing_account_id']
            isOneToOne: false
            referencedRelation: 'billing_accounts'
            referencedColumns: ['id']
          },
        ]
      }
      organization_usage_events: {
        Row: {
          id: string
          organization_id: string
          event_type: string
          quantity: number
          metadata: Json
          created_at: string
          created_by: string | null
        }
        Insert: {
          id?: string
          organization_id: string
          event_type: string
          quantity?: number
          metadata?: Json
          created_at?: string
          created_by?: string | null
        }
        Update: {
          id?: string
          organization_id?: string
          event_type?: string
          quantity?: number
          metadata?: Json
          created_at?: string
          created_by?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'organization_usage_events_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'organization_usage_events_created_by_fkey'
            columns: ['created_by']
            isOneToOne: false
            referencedRelation: 'profiles'
            referencedColumns: ['id']
          },
        ]
      }
      billing_accounts: {
        Row: {
          id: string
          owner_user_id: string
          name: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          owner_user_id: string
          name: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          owner_user_id?: string
          name?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'billing_accounts_owner_user_id_fkey'
            columns: ['owner_user_id']
            isOneToOne: false
            referencedRelation: 'users'
            referencedColumns: ['id']
          },
        ]
      }
      workspace_memberships: {
        Row: {
          id: string
          workspace_id: string
          user_id: string
          role: 'owner' | 'admin' | 'manager' | 'member' | 'viewer'
          status: 'invited' | 'active' | 'removed' | 'archived'
          invited_by: string | null
          joined_at: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          workspace_id: string
          user_id: string
          role: 'owner' | 'admin' | 'manager' | 'member' | 'viewer'
          status?: 'invited' | 'active' | 'removed' | 'archived'
          invited_by?: string | null
          joined_at?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          workspace_id?: string
          user_id?: string
          role?: 'owner' | 'admin' | 'manager' | 'member' | 'viewer'
          status?: 'invited' | 'active' | 'removed' | 'archived'
          invited_by?: string | null
          joined_at?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'workspace_memberships_workspace_id_fkey'
            columns: ['workspace_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'workspace_memberships_user_id_fkey'
            columns: ['user_id']
            isOneToOne: false
            referencedRelation: 'users'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'workspace_memberships_invited_by_fkey'
            columns: ['invited_by']
            isOneToOne: false
            referencedRelation: 'users'
            referencedColumns: ['id']
          },
        ]
      }
      organization_invitations: {
        Row: { id: string; organization_id: string; email: string; role: 'admin' | 'inspector' | 'reviewer'; status: 'pending_invite' | 'accepted' | 'revoked' | 'expired'; invited_by: string | null; invited_at: string; last_sent_at: string | null; accepted_by: string | null; accepted_at: string | null; revoked_at: string | null }
        Insert: { id?: string; organization_id: string; email: string; role: 'admin' | 'inspector' | 'reviewer'; status?: 'pending_invite' | 'accepted' | 'revoked' | 'expired'; invited_by?: string | null; invited_at?: string; last_sent_at?: string | null; accepted_by?: string | null; accepted_at?: string | null; revoked_at?: string | null }
        Update: { id?: string; organization_id?: string; email?: string; role?: 'admin' | 'inspector' | 'reviewer'; status?: 'pending_invite' | 'accepted' | 'revoked' | 'expired'; invited_by?: string | null; invited_at?: string; last_sent_at?: string | null; accepted_by?: string | null; accepted_at?: string | null; revoked_at?: string | null }
        Relationships: []
      }
      profiles: {
        Row: {
          id: string
          user_id: string
          organization_id: string
          full_name: string
          role: 'owner' | 'admin' | 'inspector' | 'reviewer'
          created_at: string | null
          inspector_role_or_title: string | null
          technician_license_number: string | null
          inspector_phone: string | null
          inspector_email: string | null
          timezone: string
          default_signature_path: string | null
          use_default_signature: boolean
          theme_preference: 'light' | 'dark' | 'system' | null
        }
        Insert: {
          id?: string
          user_id: string
          organization_id: string
          full_name: string
          role: 'owner' | 'admin' | 'inspector' | 'reviewer'
          created_at?: string | null
          inspector_role_or_title?: string | null
          technician_license_number?: string | null
          inspector_phone?: string | null
          inspector_email?: string | null
          timezone?: string
          default_signature_path?: string | null
          use_default_signature?: boolean
          theme_preference?: 'light' | 'dark' | 'system' | null
        }
        Update: {
          id?: string
          user_id?: string
          organization_id?: string
          full_name?: string
          role?: 'owner' | 'admin' | 'inspector' | 'reviewer'
          created_at?: string | null
          inspector_role_or_title?: string | null
          technician_license_number?: string | null
          inspector_phone?: string | null
          inspector_email?: string | null
          timezone?: string
          default_signature_path?: string | null
          use_default_signature?: boolean
          theme_preference?: 'light' | 'dark' | 'system' | null
        }
        Relationships: [
          {
            foreignKeyName: 'profiles_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
      company_profiles: {
        Row: {
          id: string
          organization_id: string
          company_name: string
          created_at: string | null
          facility_name: string | null
          facility_number: string | null
          facility_address_line_1: string | null
          facility_address_line_2: string | null
          facility_city: string | null
          facility_region: string | null
          facility_postal_code: string | null
          facility_country: string | null
          facility_phone: string | null
          facility_email: string | null
          permit_number: string | null
          certification_number: string | null
        }
        Insert: {
          id?: string
          organization_id: string
          company_name: string
          created_at?: string | null
          facility_name?: string | null
          facility_number?: string | null
          facility_address_line_1?: string | null
          facility_address_line_2?: string | null
          facility_city?: string | null
          facility_region?: string | null
          facility_postal_code?: string | null
          facility_country?: string | null
          facility_phone?: string | null
          facility_email?: string | null
          permit_number?: string | null
          certification_number?: string | null
        }
        Update: {
          id?: string
          organization_id?: string
          company_name?: string
          created_at?: string | null
          facility_name?: string | null
          facility_number?: string | null
          facility_address_line_1?: string | null
          facility_address_line_2?: string | null
          facility_city?: string | null
          facility_region?: string | null
          facility_postal_code?: string | null
          facility_country?: string | null
          facility_phone?: string | null
          facility_email?: string | null
          permit_number?: string | null
          certification_number?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'company_profiles_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: true
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
      documentation_sessions: {
        Row: {
          id: string
          organization_id: string
          created_by: string
          offline_client_id: string | null
          title: string
          session_type: string
          session_metadata: Json
          status: string
          archived_at: string | null
          deleted_at: string | null
          display_id: string | null
          asset_label: string | null
          vin: string | null
          odometer: string | null
          unit_number: string | null
          customer_name: string | null
          suggested_details: Json
          field_service_details: Json
          workflow_template_id: string | null
          review_status: string
          reviewed_at: string | null
          reviewed_by: string | null
          final_notes: string | null
          final_notes_ai_generated: boolean
          final_notes_updated_at: string | null
          final_notes_edited_by_user: boolean
          include_final_notes_in_export: boolean
          created_at: string | null
          updated_at: string | null
        }
        Insert: {
          id?: string
          organization_id: string
          created_by: string
          offline_client_id?: string | null
          title: string
          session_type: string
          session_metadata?: Json
          status?: string
          archived_at?: string | null
          deleted_at?: string | null
          display_id?: string | null
          asset_label?: string | null
          vin?: string | null
          odometer?: string | null
          unit_number?: string | null
          customer_name?: string | null
          suggested_details?: Json
          field_service_details?: Json
          workflow_template_id?: string | null
          review_status?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          final_notes?: string | null
          final_notes_ai_generated?: boolean
          final_notes_updated_at?: string | null
          final_notes_edited_by_user?: boolean
          include_final_notes_in_export?: boolean
          created_at?: string | null
          updated_at?: string | null
        }
        Update: {
          id?: string
          organization_id?: string
          created_by?: string
          offline_client_id?: string | null
          title?: string
          session_type?: string
          session_metadata?: Json
          status?: string
          archived_at?: string | null
          deleted_at?: string | null
          display_id?: string | null
          asset_label?: string | null
          vin?: string | null
          odometer?: string | null
          unit_number?: string | null
          customer_name?: string | null
          suggested_details?: Json
          field_service_details?: Json
          workflow_template_id?: string | null
          review_status?: string
          reviewed_at?: string | null
          reviewed_by?: string | null
          final_notes?: string | null
          final_notes_ai_generated?: boolean
          final_notes_updated_at?: string | null
          final_notes_edited_by_user?: boolean
          include_final_notes_in_export?: boolean
          created_at?: string | null
          updated_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'documentation_sessions_created_by_fkey'
            columns: ['created_by']
            isOneToOne: false
            referencedRelation: 'profiles'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'documentation_sessions_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
      documentation_items: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          client_item_id: string
          item_kind: 'observation' | 'document' | 'note'
          item_order: number
          title: string | null
          description: string | null
          include_in_report: boolean
          review_status: 'unreviewed' | 'reviewed' | 'needs_followup' | 'excluded'
          created_at: string
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          client_item_id: string
          item_kind?: 'observation' | 'document' | 'note'
          item_order?: number
          title?: string | null
          description?: string | null
          include_in_report?: boolean
          review_status?: 'unreviewed' | 'reviewed' | 'needs_followup' | 'excluded'
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          client_item_id?: string
          item_kind?: 'observation' | 'document' | 'note'
          item_order?: number
          title?: string | null
          description?: string | null
          include_in_report?: boolean
          review_status?: 'unreviewed' | 'reviewed' | 'needs_followup' | 'excluded'
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'documentation_items_session_scope_fkey'
            columns: ['documentation_session_id', 'organization_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id', 'organization_id']
          },
          {
            foreignKeyName: 'documentation_items_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
      ai_report_drafts: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          workflow_template_id: string | null
          status: string
          title: string | null
          summary: string | null
          header_fields: Json
          measurements: Json
          findings: Json
          coverage: Json
          unmapped_evidence: Json
          report_structure: Json
          confidence: number | null
          model: string | null
          prompt_version: string | null
          generated_at: string | null
          approved_at: string | null
          approved_by: string | null
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          workflow_template_id?: string | null
          status?: string
          title?: string | null
          summary?: string | null
          header_fields?: Json
          measurements?: Json
          findings?: Json
          coverage?: Json
          unmapped_evidence?: Json
          report_structure?: Json
          confidence?: number | null
          model?: string | null
          prompt_version?: string | null
          generated_at?: string | null
          approved_at?: string | null
          approved_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          workflow_template_id?: string | null
          status?: string
          title?: string | null
          summary?: string | null
          header_fields?: Json
          measurements?: Json
          findings?: Json
          coverage?: Json
          unmapped_evidence?: Json
          report_structure?: Json
          confidence?: number | null
          model?: string | null
          prompt_version?: string | null
          generated_at?: string | null
          approved_at?: string | null
          approved_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'ai_report_drafts_documentation_session_id_fkey'
            columns: ['documentation_session_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'ai_report_drafts_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'ai_report_drafts_workflow_template_id_fkey'
            columns: ['workflow_template_id']
            isOneToOne: false
            referencedRelation: 'documentation_workflow_templates'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'ai_report_drafts_approved_by_fkey'
            columns: ['approved_by']
            isOneToOne: false
            referencedRelation: 'profiles'
            referencedColumns: ['id']
          },
        ]
      }
      ai_report_draft_sections: {
        Row: {
          id: string
          ai_report_draft_id: string
          documentation_session_id: string
          organization_id: string
          section_key: string
          title: string
          body: string | null
          status: string | null
          confidence: number | null
          source_capture_ids: string[]
          sort_order: number
          metadata: Json
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          ai_report_draft_id: string
          documentation_session_id: string
          organization_id: string
          section_key: string
          title: string
          body?: string | null
          status?: string | null
          confidence?: number | null
          source_capture_ids?: string[]
          sort_order?: number
          metadata?: Json
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          ai_report_draft_id?: string
          documentation_session_id?: string
          organization_id?: string
          section_key?: string
          title?: string
          body?: string | null
          status?: string | null
          confidence?: number | null
          source_capture_ids?: string[]
          sort_order?: number
          metadata?: Json
          created_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'ai_report_draft_sections_ai_report_draft_id_fkey'
            columns: ['ai_report_draft_id']
            isOneToOne: false
            referencedRelation: 'ai_report_drafts'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'ai_report_draft_sections_documentation_session_id_fkey'
            columns: ['documentation_session_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'ai_report_draft_sections_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
      capture_items: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          documentation_item_id: string
          attachment_order: number
          attachment_kind: 'primary' | 'supporting' | 'document' | 'note'
          type: string
          storage_path: string | null
          thumbnail_path: string | null
          capture_group_id: string | null
          observation_group_id: string | null
          group_order: number | null
          evidence_event_id: string | null
          technician_note: string | null
          customer_facing_observation: string | null
          original_technician_note: string | null
          last_ai_observation: string | null
          transcript: string | null
          transcript_status: string
          note_source: string
          media_kind: string
          report_order: number | null
          include_in_report: boolean
          evidence_category: string
          severity: string | null
          deleted_at: string | null
          ai_status: string | null
          processing_status: string
          ai_summary: string | null
          ocr_text: string | null
          capture_ai_analysis: Json
          extracted_data: Json
          import_batch_id: string | null
          original_filename: string | null
          file_size_bytes: number | null
          mime_type: string | null
          content_hash_sha256: string | null
          source_kind: string
          source_uri: string | null
          source_metadata: Json
          source_created_at: string | null
          source_sent_at: string | null
          source_received_at: string | null
          event_date: string | null
          event_date_precision: string | null
          evidence_review_status: string
          evidence_excluded_reason: string | null
          duplicate_of_capture_item_id: string | null
          duplicate_status: string
          captured_at: string
          created_at: string
          updated_at: string
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          documentation_item_id?: string
          attachment_order?: number
          attachment_kind?: 'primary' | 'supporting' | 'document' | 'note'
          type: string
          storage_path?: string | null
          thumbnail_path?: string | null
          capture_group_id?: string | null
          observation_group_id?: string | null
          group_order?: number | null
          evidence_event_id?: string | null
          technician_note?: string | null
          customer_facing_observation?: string | null
          original_technician_note?: string | null
          last_ai_observation?: string | null
          transcript?: string | null
          transcript_status?: string
          note_source?: string
          media_kind?: string
          report_order?: number | null
          include_in_report?: boolean
          evidence_category?: string
          severity?: string | null
          deleted_at?: string | null
          ai_status?: string | null
          processing_status?: string
          ai_summary?: string | null
          ocr_text?: string | null
          capture_ai_analysis?: Json
          extracted_data?: Json
          import_batch_id?: string | null
          original_filename?: string | null
          file_size_bytes?: number | null
          mime_type?: string | null
          content_hash_sha256?: string | null
          source_kind?: string
          source_uri?: string | null
          source_metadata?: Json
          source_created_at?: string | null
          source_sent_at?: string | null
          source_received_at?: string | null
          event_date?: string | null
          event_date_precision?: string | null
          evidence_review_status?: string
          evidence_excluded_reason?: string | null
          duplicate_of_capture_item_id?: string | null
          duplicate_status?: string
          captured_at?: string
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          documentation_item_id?: string
          attachment_order?: number
          attachment_kind?: 'primary' | 'supporting' | 'document' | 'note'
          type?: string
          storage_path?: string | null
          thumbnail_path?: string | null
          capture_group_id?: string | null
          observation_group_id?: string | null
          group_order?: number | null
          evidence_event_id?: string | null
          technician_note?: string | null
          customer_facing_observation?: string | null
          original_technician_note?: string | null
          last_ai_observation?: string | null
          transcript?: string | null
          transcript_status?: string
          note_source?: string
          media_kind?: string
          report_order?: number | null
          include_in_report?: boolean
          evidence_category?: string
          severity?: string | null
          deleted_at?: string | null
          ai_status?: string | null
          processing_status?: string
          ai_summary?: string | null
          ocr_text?: string | null
          capture_ai_analysis?: Json
          extracted_data?: Json
          import_batch_id?: string | null
          original_filename?: string | null
          file_size_bytes?: number | null
          mime_type?: string | null
          content_hash_sha256?: string | null
          source_kind?: string
          source_uri?: string | null
          source_metadata?: Json
          source_created_at?: string | null
          source_sent_at?: string | null
          source_received_at?: string | null
          event_date?: string | null
          event_date_precision?: string | null
          evidence_review_status?: string
          evidence_excluded_reason?: string | null
          duplicate_of_capture_item_id?: string | null
          duplicate_status?: string
          captured_at?: string
          created_at?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'capture_items_documentation_item_scope_fkey'
            columns: ['documentation_item_id', 'documentation_session_id', 'organization_id']
            isOneToOne: false
            referencedRelation: 'documentation_items'
            referencedColumns: ['id', 'documentation_session_id', 'organization_id']
          },
          {
            foreignKeyName: 'capture_items_documentation_session_id_fkey'
            columns: ['documentation_session_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'capture_items_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'capture_items_import_batch_id_fkey'
            columns: ['import_batch_id']
            isOneToOne: false
            referencedRelation: 'evidence_import_batches'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'capture_items_duplicate_of_capture_item_id_fkey'
            columns: ['duplicate_of_capture_item_id']
            isOneToOne: false
            referencedRelation: 'capture_items'
            referencedColumns: ['id']
          },
        ]
      }

      evidence_import_batches: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          source_kind: string
          status: string
          file_count: number
          processed_count: number
          failed_count: number
          metadata: Json
          created_by: string | null
          created_at: string
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          source_kind?: string
          status?: string
          file_count?: number
          processed_count?: number
          failed_count?: number
          metadata?: Json
          created_by?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          source_kind?: string
          status?: string
          file_count?: number
          processed_count?: number
          failed_count?: number
          metadata?: Json
          created_by?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: [
          {
            foreignKeyName: 'evidence_import_batches_documentation_session_id_fkey'
            columns: ['documentation_session_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'evidence_import_batches_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'evidence_import_batches_created_by_fkey'
            columns: ['created_by']
            isOneToOne: false
            referencedRelation: 'profiles'
            referencedColumns: ['id']
          },
        ]
      }
      evidence_entities: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          entity_type: string
          display_name: string
          normalized_name: string | null
          description: string | null
          attributes: Json
          suggestion_source: string
          review_status: string
          confidence: number | null
          provenance: Json
          created_by: string | null
          reviewed_by: string | null
          reviewed_at: string | null
          created_at: string
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          entity_type: string
          display_name: string
          normalized_name?: string | null
          description?: string | null
          attributes?: Json
          suggestion_source?: string
          review_status?: string
          confidence?: number | null
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          entity_type?: string
          display_name?: string
          normalized_name?: string | null
          description?: string | null
          attributes?: Json
          suggestion_source?: string
          review_status?: string
          confidence?: number | null
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: []
      }
      evidence_assertions: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          assertion_type: string
          statement: string
          normalized_statement: string | null
          attributes: Json
          suggestion_source: string
          review_status: string
          confidence: number | null
          provenance: Json
          created_by: string | null
          reviewed_by: string | null
          reviewed_at: string | null
          created_at: string
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          assertion_type?: string
          statement: string
          normalized_statement?: string | null
          attributes?: Json
          suggestion_source?: string
          review_status?: string
          confidence?: number | null
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          assertion_type?: string
          statement?: string
          normalized_statement?: string | null
          attributes?: Json
          suggestion_source?: string
          review_status?: string
          confidence?: number | null
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: []
      }
      evidence_deliverables: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          deliverable_type: string
          title: string
          status: string
          version_number: number
          finalized_at: string | null
          finalized_by: string | null
          supersedes_deliverable_id: string | null
          summary: string | null
          content: Json
          source_ids: Json
          provenance: Json
          generated_by: string | null
          generated_at: string
          created_at: string
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          deliverable_type: string
          title: string
          status?: string
          version_number?: number
          finalized_at?: string | null
          finalized_by?: string | null
          supersedes_deliverable_id?: string | null
          summary?: string | null
          content?: Json
          source_ids?: Json
          provenance?: Json
          generated_by?: string | null
          generated_at?: string
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          deliverable_type?: string
          title?: string
          status?: string
          version_number?: number
          finalized_at?: string | null
          finalized_by?: string | null
          supersedes_deliverable_id?: string | null
          summary?: string | null
          content?: Json
          source_ids?: Json
          provenance?: Json
          generated_by?: string | null
          generated_at?: string
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: []
      }
      evidence_relationships: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          source_type: string
          source_id: string
          target_type: string
          target_id: string
          relationship_type: string
          relationship_label: string | null
          confidence: number | null
          suggestion_source: string
          review_status: string
          provenance: Json
          created_by: string | null
          reviewed_by: string | null
          reviewed_at: string | null
          rejected_reason: string | null
          created_at: string
          updated_at: string
          deleted_at: string | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          source_type: string
          source_id: string
          target_type: string
          target_id: string
          relationship_type: string
          relationship_label?: string | null
          confidence?: number | null
          suggestion_source?: string
          review_status?: string
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          rejected_reason?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          source_type?: string
          source_id?: string
          target_type?: string
          target_id?: string
          relationship_type?: string
          relationship_label?: string | null
          confidence?: number | null
          suggestion_source?: string
          review_status?: string
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          rejected_reason?: string | null
          created_at?: string
          updated_at?: string
          deleted_at?: string | null
        }
        Relationships: []
      }

      template_imports: {
        Row: {
          id: string
          organization_id: string
          filename: string
          source_file_path: string
          ai_status: string
          extracted_structure: Json
          created_by: string | null
          created_at: string
        }
        Insert: {
          id?: string
          organization_id: string
          filename: string
          source_file_path: string
          ai_status?: string
          extracted_structure?: Json
          created_by?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          organization_id?: string
          filename?: string
          source_file_path?: string
          ai_status?: string
          extracted_structure?: Json
          created_by?: string | null
          created_at?: string
        }
        Relationships: []
      }
      documentation_workflow_templates: {
        Row: {
          id: string
          organization_id: string | null
          name: string
          description: string | null
          template_type: string
          source_import_id: string | null
          required_evidence: Json
          recommended_evidence: Json
          sections: Json
          fields: Json
          pdf_layout: Json
          signature_requirements: Json
          status: string
          created_by: string | null
          created_at: string
          updated_at: string
          profiles?: { full_name: string } | null
        }
        Insert: {
          id?: string
          organization_id?: string | null
          name: string
          description?: string | null
          template_type?: string
          source_import_id?: string | null
          required_evidence?: Json
          recommended_evidence?: Json
          sections?: Json
          fields?: Json
          pdf_layout?: Json
          signature_requirements?: Json
          status?: string
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Update: {
          id?: string
          organization_id?: string | null
          name?: string
          description?: string | null
          template_type?: string
          source_import_id?: string | null
          required_evidence?: Json
          recommended_evidence?: Json
          sections?: Json
          fields?: Json
          pdf_layout?: Json
          signature_requirements?: Json
          status?: string
          created_by?: string | null
          created_at?: string
          updated_at?: string
        }
        Relationships: []
      }
      template_required_evidence: {
        Row: {
          id: string
          template_id: string
          organization_id: string | null
          label: string
          evidence_key: string
          requirement_type: string
          match_terms: string[]
          sort_order: number
          created_at: string
        }
        Insert: {
          id?: string
          template_id: string
          organization_id?: string | null
          label: string
          evidence_key: string
          requirement_type?: string
          match_terms?: string[]
          sort_order?: number
          created_at?: string
        }
        Update: {
          id?: string
          template_id?: string
          organization_id?: string | null
          label?: string
          evidence_key?: string
          requirement_type?: string
          match_terms?: string[]
          sort_order?: number
          created_at?: string
        }
        Relationships: []
      }
      signature_captures: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          signature_type: string
          signer_name: string
          signature_image_path: string
          signed_at: string
          created_by: string | null
          created_at: string
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          signature_type: string
          signer_name: string
          signature_image_path: string
          signed_at?: string
          created_by?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          signature_type?: string
          signer_name?: string
          signature_image_path?: string
          signed_at?: string
          created_by?: string | null
          created_at?: string
        }
        Relationships: []
      }
      report_share_tokens: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          token: string
          link_kind: string
          deliverable_id: string | null
          expires_at: string | null
          disabled_at: string | null
          view_count: number
          last_viewed_at: string | null
          created_by: string | null
          created_at: string
          documentation_sessions?: {
            id: string
            title: string
            organization_id: string
          } | null
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          token: string
          link_kind?: string
          deliverable_id?: string | null
          expires_at?: string | null
          disabled_at?: string | null
          view_count?: number
          last_viewed_at?: string | null
          created_by?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          token?: string
          link_kind?: string
          deliverable_id?: string | null
          expires_at?: string | null
          disabled_at?: string | null
          view_count?: number
          last_viewed_at?: string | null
          created_by?: string | null
          created_at?: string
        }
        Relationships: []
      }

      exports: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          export_type: string
          status: string
          metadata: Json
          created_by: string | null
          created_at: string
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          export_type?: string
          status?: string
          metadata?: Json
          created_by?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          export_type?: string
          status?: string
          metadata?: Json
          created_by?: string | null
          created_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'exports_documentation_session_id_fkey'
            columns: ['documentation_session_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'exports_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
      timeline_events: {
        Row: {
          id: string
          documentation_session_id: string
          organization_id: string
          capture_item_id: string | null
          event_time: string
          title: string
          description: string | null
          event_type: string
          event_start_at: string | null
          event_end_at: string | null
          event_date_precision: string
          timezone: string | null
          source_kind: string
          review_status: string
          confidence: number | null
          provenance: Json
          created_by: string | null
          reviewed_by: string | null
          reviewed_at: string | null
          updated_at: string
          deleted_at: string | null
          created_at: string
        }
        Insert: {
          id?: string
          documentation_session_id: string
          organization_id: string
          capture_item_id?: string | null
          event_time?: string
          title: string
          description?: string | null
          event_type: string
          event_start_at?: string | null
          event_end_at?: string | null
          event_date_precision?: string
          timezone?: string | null
          source_kind?: string
          review_status?: string
          confidence?: number | null
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          updated_at?: string
          deleted_at?: string | null
          created_at?: string
        }
        Update: {
          id?: string
          documentation_session_id?: string
          organization_id?: string
          capture_item_id?: string | null
          event_time?: string
          title?: string
          description?: string | null
          event_type?: string
          event_start_at?: string | null
          event_end_at?: string | null
          event_date_precision?: string
          timezone?: string | null
          source_kind?: string
          review_status?: string
          confidence?: number | null
          provenance?: Json
          created_by?: string | null
          reviewed_by?: string | null
          reviewed_at?: string | null
          updated_at?: string
          deleted_at?: string | null
          created_at?: string
        }
        Relationships: [
          {
            foreignKeyName: 'timeline_events_capture_item_id_fkey'
            columns: ['capture_item_id']
            isOneToOne: false
            referencedRelation: 'capture_items'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'timeline_events_documentation_session_id_fkey'
            columns: ['documentation_session_id']
            isOneToOne: false
            referencedRelation: 'documentation_sessions'
            referencedColumns: ['id']
          },
          {
            foreignKeyName: 'timeline_events_organization_id_fkey'
            columns: ['organization_id']
            isOneToOne: false
            referencedRelation: 'organizations'
            referencedColumns: ['id']
          },
        ]
      }
    }
    Views: Record<string, never>
    Functions: {
      business_index: { Args: Record<never, never>; Returns: Json }
      business_workspace: { Args: {p_team: string}; Returns: Json }
      business_action: { Args: {p_team: string; p_op: string; p_body: Json}; Returns: undefined }
      cred_recovery_allowed: { Args: { mail_key: string; source_key: string }; Returns: boolean }
      soft_delete_documentation_item: {
        Args: {
          p_session_id: string
          p_documentation_item_id: string
        }
        Returns: Array<{ storage_path: string | null }>
      }
      finalize_evidence_deliverable: {
        Args: {
          p_deliverable_id: string
        }
        Returns: Json
      }
      increment_deliverable_share_token_view: {
        Args: {
          p_token_id: string
        }
        Returns: Database['public']['Tables']['report_share_tokens']['Row']
      }
      start_personal_preview: { Args: { p_owner: string; p_name: string }; Returns: string }
      start_personal_account: { Args: { p_owner: string; p_name: string }; Returns: string }
      create_onboarding_workspace: {
        Args: {
          p_full_name: string
          p_company_name: string
          p_industry: string
          p_plan?: string
        }
        Returns: string
      }
      set_organization_stripe_customer: {
        Args: {
          p_organization_id: string
          p_stripe_customer_id: string
        }
        Returns: void
      }
      sync_organization_subscription: {
        Args: {
          p_organization_id?: string | null
          p_stripe_customer_id?: string | null
          p_stripe_subscription_id?: string | null
          p_plan?: string | null
          p_subscription_status?: string | null
          p_current_period_end?: string | null
        }
        Returns: void
      }
    }
    Enums: Record<string, never>
    CompositeTypes: Record<string, never>
  }
}
