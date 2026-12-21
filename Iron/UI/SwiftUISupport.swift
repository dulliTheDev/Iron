//
//  SwiftUISupport.swift
//  Iron
//
//  Created by Karim Abou Zeid on 18.09.20.
//  Copyright © 2020 Karim Abou Zeid Software. All rights reserved.
//

import SwiftUI

struct TextCaseNil: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 14.0, *) {
            content.textCase(nil)
        } else {
            content
        }
    }
}

extension View {
    @ViewBuilder
    func textCaseCompat_nil() -> some View {
        if #available(iOS 14.0, *) {
            textCase(nil)
        } else {
            self
        }
    }
}

extension View {
    @ViewBuilder
    func listStyleCompat_InsetGroupedListStyle() -> some View {
        if #available(iOS 14.0, *) {
            listStyle(InsetGroupedListStyle())
        } else {
            listStyle(GroupedListStyle())
        }
    }
}

extension View {
    @ViewBuilder
    func redacted_compat() -> some View {
        if #available(iOS 14.0, *) {
            redacted(reason: .placeholder)
        }
    }
}

extension View {
    /// Applies a modifier to a view conditionally.
    ///
    /// - Parameters:
    ///   - condition: The condition to determine if the content should be applied.
    ///   - content: The modifier to apply to the view.
    /// - Returns: The modified view.
    @ViewBuilder func modifier<T: View>(
        if condition: @autoclosure () -> Bool,
        then content: (Self) -> T
    ) -> some View {
        if condition() {
            content(self)
        } else {
            self
        }
    }
    
    /// Applies a modifier to a view conditionally.
    ///
    /// - Parameters:
    ///   - condition: The condition to determine the content to be applied.
    ///   - trueContent: The modifier to apply to the view if the condition passes.
    ///   - falseContent: The modifier to apply to the view if the condition fails.
    /// - Returns: The modified view.
    @ViewBuilder func modifier<TrueContent: View, FalseContent: View>(
        if condition: @autoclosure () -> Bool,
        then trueContent: (Self) -> TrueContent,
        else falseContent: (Self) -> FalseContent
    ) -> some View {
        if condition() {
            trueContent(self)
        } else {
            falseContent(self)
        }
    }
}

extension View {
    /// Keep a full page available for long lists, including when a search field has focus.
    @ViewBuilder
    func selectionSheet() -> some View {
        if #available(iOS 18, *) {
            self.presentationSizing(.page)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        } else if #available(iOS 16, *) {
            self.presentationDetents([.large])
                .presentationDragIndicator(.visible)
        } else {
            self
        }
    }

    @ViewBuilder
    func selectionPicker() -> some View {
        if #available(iOS 16, *) {
            self.pickerStyle(.navigationLink)
        } else {
            self
        }
    }

    func selectionLabel() -> some View {
        self.lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
    }
}

extension View {
    @ViewBuilder
    func detailActions<Actions: View, Edit: View>(
        legacy: @escaping () -> Void,
        @ViewBuilder actions: () -> Actions,
        @ViewBuilder edit: () -> Edit
    ) -> some View {
        if #available(iOS 14, *) {
            let menu = Menu(content: actions) {
                Label("More actions", systemImage: "ellipsis")
            }
            let editor = edit()
            self.toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    menu
                    editor
                }
            }
        } else {
            self.navigationBarItems(trailing: HStack(spacing: 16) {
                Button(action: legacy) { Image(systemName: "ellipsis") }
                edit()
            })
        }
    }
}
