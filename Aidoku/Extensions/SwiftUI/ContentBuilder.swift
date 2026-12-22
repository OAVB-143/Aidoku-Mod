//
//  ContentBuilder.swift
//  Aidoku
//
//  Lets the app build with Xcode 26, whose SDK only has the older name.
//

#if compiler(<6.4)
import SwiftUI

typealias ContentBuilder = ViewBuilder
#endif
